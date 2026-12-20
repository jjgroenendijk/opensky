---
type: Subsystem
title: Papyrus virtual machine
description: Bounded execution of Skyrim PEX functions - explicit frames, calls and suspension, the
  native registry, the deterministic scheduler, bounds, the tally, and the choices OpenSky
  makes where the references are silent.
tags: [engine, papyrus, virtual-machine, bytecode]
---

# Papyrus virtual machine

The language rules, the time budget, native timing, and state order of the game are on [the Skyrim
page](../../skyrim/scripting/papyrus-vm.md).

OpenSky runs the typed instructions the [PEX decoder](pex.md) produces. Three types make
the core, and none of them knows about the world:

- `PapyrusRuntime` owns the script library, instances, opaque object handles, the native registry,
  the limits, and the tally.
- `PapyrusInterpreter` is made for one call. It owns the remaining instruction budget and the frame
  stack.
- `PapyrusScheduler` moves suspended calls forward only from injected fixed steps and game clock
  samples.

The [Papyrus world runtime](papyrus-world.md) puts this core inside the engine loop. The
world natives are on the [activation](papyrus-activation.md),
[actor and faction](papyrus-actor-natives.md), [spell](papyrus-spell-natives.md),
[timer](papyrus-timers.md), [quest](papyrus-quests.md), and
[session](papyrus-session-natives.md) pages.

## Values

Arrays keep their element type and are shared by reference, so a callee that changes an array
changes the caller's array too. Arrays of arrays and Fallout 4 structs do not exist here.

## Instances

The runtime finds scripts by name, ignoring case. A new instance gets storage for its script and
every parent. It starts in the automatic state of the first script, from child to parent, that names
one.

A handle does not need an instance. `VMAD` may inject a world object whose scripts are not loaded.
A method call on that handle goes straight to native dispatch, and the script name is the declared
Papyrus type of the receiver.

A function of a script that holds variables needs an instance to run on. A cast of a form to
such a script gives `None` when the form has no instance of it, as a cast to a script the form
does not carry does in the game. A call whose receiver is declared as such a script, on a handle
without an instance, is skipped like a call on `None`. A cast to an engine type, such as `Actor`
or `Form`, still passes, because those scripts hold no variables. A cast to `Actor` follows the
form, not its scripts: an actor reference whose only script extends `ObjectReference`, such as a
horse with `DefaultDisableSelfOnLoad`, still casts to `Actor`. A call on it then runs the `Actor`
function, such as `GetActorBase`, because the call goes to the type the receiver is declared as
when the form's scripts do not extend that type.

Example: `(akActivator as DefaultActivateSelf)` on a lever that carries only `TrapLever` gives
`None`, so the call after it is skipped and counted as a call on `None`.

Variables are stored under the script that declared them, and a function reads the scope of its own
script first. When its own script declares no such name, lookup walks up the parent chain. The
initial-values table replaces the first match from child to parent after checking the type. This is
the seam [VMAD binding](vmad.md) uses: it resolves direct object form IDs and uses the automatic
backing variable name stored in the PEX.

## Frames and execution

A frame holds the function, its script, the instance handle if any, parameters and locals, the
instruction pointer, and what to do on completion: return the result, assign it into the caller, or
drop a setter's result.

A branch offset is the one on the Skyrim page. A target equal to the instruction count ends the
function with its declared default. Any other out-of-range target is a fault.

All 36 PEX opcodes run: scalar (`nop`, assign, cast, return, not, negate), integer and float math,
comparisons, jumps, method, parent, and static calls, property get and set, string concatenation,
and the six array operations.

Integer add, subtract, multiply, and negate wrap in 32-bit two's complement, so hostile operands
cannot trap Swift. Division widens to 64 bits first, which also handles `Int32.min / -1`.

## Name resolution

Papyrus names ignore case, so a lookup by name folds both names first. The run loop must
not do that for each instruction. The first time a script is used, the runtime builds a
`PapyrusScriptIndex` for it:

- Each function is compiled once. Its parameters and locals get slots in an array, and
  every identifier spelling its instructions use is bound to a slot, to `self`, to a
  discard (`::NoneVar`), or to a member that the instance holds.
- Functions are found by folded state and function name, and each spelling seen at a call
  site is remembered.
- A member variable is found once per spelling, walking up the parent chain.

Any change to the script library drops every index, because a newly loaded parent can
change what a name means.

The scripting modules also build optimized in Debug, as the image kernels do. A busy loop
runs for the whole instruction slice every frame, so an unoptimized interpreter costs a
lot of frame time in a Debug app.

## Calls and suspension

A call pushes a frame onto the interpreter's own array. PEX never calls PEX through Swift
recursion.

Method lookup starts at the receiver's root script. `callparent` starts at the parent of the
function's own script. A static call targets the named script's empty-state function. A native flag,
or a call with no decoded body, goes to native dispatch.

A receiver with no script of its own, such as the player or a `Location`, is looked up on the
type the caller declares for it. That script and its parents load on first use. A function the
chain writes in Papyrus runs on the receiver: `ObjectReference.IsInInterior` calls
`GetParentCell` and `Cell.IsInterior`, and `Actor.SetAV` calls `SetActorValue`. A native goes to
dispatch under the name of the script that declares it, so `Location.HasKeyword` reaches
`Form.HasKeyword`.

During play, scripts load off the main actor. A cell's attach waits until its scripts have
loaded, and also the scripts their code names in a static call. `DartTrap` calls
`Custom.countLinks` to count its ports. If `custom.pex` were still loading, the call would go
to native dispatch as unknown and return 0, so the trap would fire from no port.

A native returns a value, a failure with a reason, a suspension request, or a stated deviation. An
unknown `(script, function)` pair is logged and tallied, and the call returns its declared default.
A native failure does the same and keeps its reason. This keeps vanilla scripts moving without
inventing world state, and without treating an unknown native as a success.

A suspension keeps the request, the frames, and where the result goes. It can be resumed once. With
no value given, the declared default is assigned. A second resume is a fault.

## Native registry

The registry keys functions by script and function name, ignoring case. The standard registry
installs these families:

| Family | Headless policy |
| --- | --- |
| `Debug`: `Trace`, `MessageBox` | A bounded log and unified logging |
| `Utility`: `Wait`, `WaitGameTime`, `RandomInt`, `RandomFloat` | Suspend on the injected clock, or use a seeded generator |
| `Math`: 13 functions | Deterministic binary32 math |
| `ObjectReference` animation: `PlayAnimation`, `PlayAnimationAndWait` | Return true, and log and tally a deferred animation |
| `ObjectReference.PlayGamebryoAnimation` | Returns false, and logs and tallies a deferred animation |
| World families: `ObjectReference`, `GlobalVariable`, `Game`, `Quest`, `Actor`, `Faction`, `Spell` | Fail with a reason, so the declared default is used |

Without a world, every world native fails with a reason. With one, they act through
[the world bridge](papyrus-activation.md#the-world-bridge). The world families are on the
pages linked at the top, and also in [crime](../crime/bounty.md), [barter](../items/barter.md),
[perks](../progression/perks.md), [skill advancement](../progression/skill-advancement.md), and
[character leveling](../progression/character-leveling.md).

`Game.AddPerkPoints` is vanilla: the install's `Game.pex` declares it native.
`Game.GetPerkPoints` and `Game.ModPerkPoints` are SKSE functions: the Creation Kit wiki declares
both as SKSE additions to `Game`, and nothing else can read or write the perk point pool from a
script. OpenSky aims to support SKSE at the script level, never at the binary level.
`Game.SetPerkPoints` is SKSE too; a negative count gives 255, as the wiki says. All of them refuse
when the session runs no character leveling, because zero would read as a player who spent every
point. `Actor.SetDoingFavor` is bound to the dialogue runtime: entering and leaving favour mode says
the speaker's Favors tab lines ([dialogue](../../skyrim/dialogue/runtime.md#favour-lines)).

The corpus census found no string native that can be answered honestly without the world, and
string basics are opcodes, not natives. So they stay visible as unknowns instead of getting
plausible stubs. The animation calls are the only family that succeeds without an effect, and every
call is counted.

## Scheduler

`Utility.Wait` wakes after a whole number of fixed steps. A wake records the tick it started on and
compares whole ticks, `Double(tickCount - startTick) * fixedStepSeconds`. Adding 1/30 thirty times
drifts past 1.0, so the older form woke `Utility.Wait(1.0)` on step 31 instead of step 30.

`Utility.WaitGameTime` wakes after enough forward game hours. The first clock sample sets the
baseline. A backward jump adds zero. A forward jump adds at most 24 game hours per tick, so a clock
scrub cannot release an unbounded queue.

Calls due on the same tick resume in the order they were registered. A resumed call may suspend
again and takes its new place. A wait lasts at least one tick, so `Utility.Wait(0)` in a loop yields
a frame, as in the game.

A call that runs through its instruction slice yields as if it called `Utility.Wait(0)`, and goes
on with a new slice in the next tick. So a busy loop keeps running without a fault.

### The step budget

OpenSky counts instructions instead of time, because the scheduler never reads the wall clock and
a test must give the same result on every machine. In the world runtime all scripts share
`PapyrusTickBudget.instructions` per fixed step:

- Due calls resume oldest first while instructions are left. A call that is not reached keeps its
  place. A call that runs out yields and goes to the back, so every busy loop gets a turn within a
  few steps.
- An event that starts after the budget is spent yields before its first instruction and waits its
  turn in the same queue. So busy loops cannot starve new events.
- A loop that waits, like `CritterSpawn` in `Utility.Wait`, costs a few instructions per wake.
  `CWArrowVolleyParentScript` checks a battle-phase value in a loop with no wait, so it spends
  instructions every step.

The default is 4,000 instructions per 1/30 s step. At 60 frames per second a step holds two game
frames, so 2.4 ms of the game's budget. On Apple Silicon a Release build runs about that many
instructions in that time. Outside a world step, for example while VMAD binding runs a property
setter, nothing limits a call.

## Native timing

The game's native timing is on the Skyrim page.

`PapyrusNativeTimingTable` gives every native one class: non-delayed, delayed, or latent. The two
lists hold only the names from the wiki categories. Every other native is delayed. Mod functions
in the latent category, such as the `ANDR PapyrusFunctions` pages, are left out. The wiki is
written by the community, so where the install disagrees with a label, the install wins.

`PapyrusRuntime.nativeTiming` picks the mode:

- `.game`: a delayed or latent native that returns at once still answers one fixed step later.
  The interpreter suspends the call with the value, and the scheduler wakes it on the next step.
  The call does not hold its instance, so a queued event on the same instance can run first.
- `.runToEnd`: only a native that suspends itself takes time.

The app starts every session in `.game`. A headless `PapyrusRuntime` defaults to `.runToEnd`, so
a parser or native test sees the result of a call at once. Example: a script that calls `AddItem`
20 times finishes 20 steps after it starts under `.game`, and in one step under `.runToEnd`.

`make test PLAN=RealData` checks the table against the local wiki mirror and writes the natives that
have no wiki page to `.logs/native-timing/report.txt`. It skips when the mirror is missing.

An automatic property reads and writes its backing variable in its script's storage. A getter or
setter with a body runs as an ordinary frame. A missing accessor, variable, property, or receiver is
a fault.

A new array takes its element type from the destination and fills each slot with the default.
Negative and over-limit lengths are refused. Get and set check bounds, and set converts to the
element type. Find searches forward from `max(0, start)`. Reverse find treats a negative start as
the last element and clamps any other start to the last index. Both return -1 when nothing matches.

## States

The order a function resolves in is on the Skyrim page.

`GotoState` and `GetState` are built into the VM when called on an instance. `GotoState` runs
`OnEndState` in the old state, switches, then runs `OnBeginState` in the new state, all before the
calling function goes on. Both hooks resolve like any other function, so a state without one uses
the empty state's. Trap scripts fire from these hooks: a pressure plate activates itself in
`active.onBeginState`.

## Bounds and faults

| Limit | Default | Bounds |
| --- | ---: | --- |
| Instruction slice | 100,000 | Loops and all nested calls, per resume |
| Step budget | 4,000 | Every script together, per fixed step of the world runtime |
| Call depth | 256 | The frame stack |
| Inheritance depth | 64 | Parent walks, and finds cycles |
| Array length | 100,000 | Allocation and linear search |
| Tally names | 256 | Distinct native names |
| Fault records | 64 | Kept fault detail |
| Native call records | 1,024 | The recorder tail |

A fault is a value, and the runtime stays usable after one.

The tally lives as long as the runtime. Its totals have no cap, and every name table filled from
script data is capped.

## Deviations

The public references do not fully describe the VM. These are OpenSky's choices:

- Names and string equality ignore case. The first spelling seen is kept.
- A malformed object can declare one variable name twice, or twice with different case. The
  references do not say what the game does then. The first declaration wins, because every lookup
  by name finds the first match. `PapyrusTally.duplicateVariableTotal` counts each skipped one.
- A method call on `None` returns its declared default and the function goes on, as the game logs
  "Cannot call ... on a None object" and continues. A property read on `None` gives the default, and
  a write is dropped. A `None` array has length 0 and finds nothing, as the wiki's "Arrays
  (Papyrus)" page says. An element read on it gives the default, and a write is dropped.
  `PapyrusTally.noneReceiverTotal` counts every one.
- A failed cast faults the call. The wiki gives valid cast directions but no failure value. A handle
  with no instance is accepted as any engine type, because this layer has no world type registry.
  Before it faults, a cast tries another instance on the same form whose script has the target type,
  because the game keeps all scripts of one form in one object.
- Float equality allows four ULPs of relative difference. The wiki says the game uses a small
  epsilon but does not give it.
- Division or modulo by zero is a fault. The wiki calls the result undefined and says the game logs
  an error.
- Integer overflow wraps. The references give the width but not the overflow rule.
- Running off the end of a function returns the declared default.
- An unknown or failed native returns its declared default after logging, because aborting would
  hide what the script does next.
- Array find start clamping and the 100,000 element cap are defensive policy. The opcode table does
  not give either.
