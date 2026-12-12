---
type: Subsystem
title: Papyrus world runtime
description: How the Papyrus VM runs inside the engine loop - main-actor confinement, the fixed-step
  frame hook, the event queue and its budget, instance lifecycle over cell streaming, script state
  in a save, and the lazy script library.
tags: [engine, papyrus, streaming, save]
---

# Papyrus world runtime

`PapyrusWorldRuntime` puts the [Papyrus VM](papyrus-vm.md) inside the engine loop. It owns
one VM runtime and one scheduler, plus what the world needs and the core has none of: an instance per
script on each reference, one event queue, and a fixed-step tick run once per drawn frame.

It is confined to the main actor, like the [world state store](runtime-state.md). Every field
is read and written on the thread that runs `draw(in:)`, so nothing between a streamed cell and its
scripts needs a lock.

An instance key is a `ReferenceKey` plus the script name in lower case. Keys sort by reference, then
by script name. That order makes attach order, event order, and save bytes deterministic.

## Frame hook and fixed step

The renderer calls the world update once per drawn frame. Inside a frame the order is: move the
camera, run the frame handlers (cell streaming and the HUD), advance the game clock, update the world
simulation, then weather, animation, particles, and audio. Scripts run after the clock on purpose, so
a script waking on game time sees this frame's clock.

The frame handler list is ordered and has no removal. The streamer is registered before the HUD,
so it runs first.

Menu pause reaches the VM as a clock, not a branch. A paused frame delivers a delta of exactly zero
and the hook still runs ([menu mode](menu-mode.md)). The world runtime never reads the wall
clock or a pause flag.

`Utility.Wait` does not count time in a menu, and `Utility.WaitMenuMode` does
([WaitMenuMode - Utility](https://ck.uesp.net/wiki/WaitMenuMode_-_Utility)). So the frame also hands
the VM the time a menu paused the world for, in whole fixed steps of menu time. A menu step moves
only the `WaitMenuMode` waits, and resumes the ones that are due, so such a timer finishes while a
menu is open. `IsInMenuMode` is true while that call runs. Events, update timers, and the other waits
stay paused. A resumed call that then waits on anything else goes on in world time.

`Utility.Wait` counts real time, not game time, so the timescale does not change it. Each update
adds at most 0.166 s, so a long frame does not end a wait early. A wait keeps counting after the
script's reference unloads or is disabled. A wait of 0 or less resumes at once, and the longest
wait is 86,400 s.

- One fixed step ticks the scheduler, settles what woke, then drains the event queue up to the
  budget. Tests and the offscreen path drive this directly.
- Advancing by a delta adds it to an accumulator and runs whole steps only, so the frame rate never
  changes the simulation. A delta of zero or less does nothing. One advance runs at most 4 steps,
  and the accumulator is then clamped to 4 steps, so a stall of several seconds does not turn into
  minutes of catch-up.

The offscreen renderer drives the hook with the same fixed 1/30 second step it uses for animation,
and never advances the game clock.

## Event queue

There is one first-in, first-out queue for the whole world. An event queued earlier runs no later
than one queued after it. Events are always queued, never run inline, so an attach never re-enters
the VM from inside streaming.

A handler that uses up its instruction slice holds its instance. The instance's later events wait,
in order, until that handler finishes or reaches a latent call. Other instances run past it. A
skipped event goes back ahead of the rest of the queue, so the queue never reorders.

A latent call, such as `Utility.Wait`, releases the instance, so its next event runs while the first
handler waits. Under game timing every delayed native releases it too
([native timing](papyrus-vm.md#native-timing)). So a script that changes its state after
an external call races with its next event, and a `GotoState` before the call guards it, as in the
game. The game does the same: a thread unlocks its object during a latent call (Creation
Kit wiki, "Threading Notes (Papyrus)"). Example: `CritterSpawn` waits in a loop in `OnLoad` for as
long as its cell is loaded, and its `OnCellLoad` still runs.

A drain stops when the tick has run 32 events. The rest waits for the next tick. 32 events drains a
ten-script cell in one step, because an attach queues three events per instance, and a mass attach
carries over instead of stalling a frame.

All scripts share one instruction budget per tick, resumed calls and new events together. The
[scheduler](papyrus-vm.md#scheduler) explains how the budget is spent and why its default is
4,000 instructions.

`OnInit` fires once ever per instance. The fired set is saved. A pending set covers the gap between
queuing and running, so a rebuild in between cannot queue a second one. Whether a function exists is
checked with the interpreter's own method lookup, so state priority applies.

## Skips

Bad or unknown input must not stop the world, so these are counted, never faults:

| Reason | When |
| --- | --- |
| `removedScript` | The `VMAD` entry is flagged removed |
| `missingScript` | The script is not in the library and cannot be loaded |
| `instanceCreationFailed` | Making the instance threw |
| `bindingFailed` | A `VMAD` property could not be bound |
| `retiredEventTarget` | The instance was retired before its event ran |
| `undefinedEventFunction` | No script in the chain defines the function. This is the common case |
| `unknownSaveScript` | A saved instance names a script this session cannot make |
| `unknownSaveVariable` | A saved variable does not exist on the instance |
| `unrestorableSaveCall` | A saved call names a script, function, or instance that is not there |

A repeat `OnInit` is also a counted no-op.

## Instances over cell streaming

The [cell streamer](cell-streaming.md) announces a cell attach, with a flag for a first
integration, and a cell detach. It does not depend on the VM. A scene with no cell location, such as
a door target whose `CELL` failed to resolve, is not announced, because the location is the key
instances are filed under.

Four streaming paths needed a rule:

- A world state rebuild attaches with first integration false, so load events do not fire again.
- A cell staged offscreen during a coverage change announces nothing until the change commits. Cells
  are then announced in sorted order, first integration true only when no scene was replaced at that
  spot. Dropping staged cells announces no detach, because they never attached.
- An interior door transition is a first integration unless it is a rebuild, and detaches the old
  interior only then.
- An exterior door arrival detaches the old interior, but not the scene it replaces at the target
  spot. That scene has the same location key, so detaching it would retire instances the attach
  makes again.

Attach walks the cell's references in sorted order, in two passes. The first makes every missing
instance. The second binds `VMAD` properties once every instance exists, so a property naming
another reference in the same cell gets a live handle. A reference with several scripts is
represented by the instance with the lowest script name. On a first integration each instance gets
`OnInit` (if never fired), `OnCellAttach`, then `OnLoad`.

A reference runs the `VMAD` scripts of its base object as well as its own. The flags value of each
reference entry decides how a script of the same name combines with the base's. For example, 1 adds
the reference's property values to the base's script, and 3 stops both. The full rules are in
[VMAD](../formats/vmad.md#header-and-scripts). The base can be any record type, such as `ACTI`,
`ARMO`, or `LIGH`. An actor's base is its `NPC_` after the template rule for scripts
([actor resolution](actor-resolution.md)). The game's attach order is not fixed by the data, so
OpenSky attaches base scripts first, then the reference's own.

Detach queues `OnUnload` then `OnCellDetach` on each instance in sorted order, the reverse of the
attach order. An instance that handles neither and has no waiting call retires at once. One that
handles either, or has a call in a wait, retires at the end of the first step in which it has no
queued event and no waiting call, so its handlers run on a live instance and its waits finish, as
in the game. An attach of the cell before that keeps the instance. Retiring removes the
instance, its queued events, and its waiting calls, so none of them resumes on a missing instance. A
persistent instance gets both events and stays.

## Player events

After a save loads, each script on the player, alias scripts included, gets `OnPlayerLoadGame`. Each
frame compares the location of the player's cell with the last frame's. A change queues
`OnLocationChange(akOldLoc, akNewLoc)` on the player's scripts, with `None` for the wilderness. The
first frame after a load only records the location. A frame whose player cell is not resident yet
is skipped, so a cell that streams in is not read as a trip through the wilderness.

A finished fast travel queues `OnPlayerFastTravelEnd(afTravelGameTimeHours)` on the player's
scripts, with the game hours the trip took.

## Furniture and spell events

An actor that a package seats in furniture gets `OnSit(akFurniture)`, and `OnGetUp(akFurniture)`
when it stands up. The player does not sit in furniture yet, so the player gets neither. Every
cast that the caster runtime completes, fire-and-forget or the start of a concentration spell,
queues `OnSpellCast(akSpell)` on the caster's scripts. Sources: the Creation Kit wiki pages
"OnSit - Actor", "OnGetUp - Actor", and "OnSpellCast - ObjectReference".

## Combat events

Each frame reads the combat activity of every actor whose scripts handle `OnCombatStateChanged`.
A change from the last frame queues `OnCombatStateChanged(akTarget, aeCombatState)`, with 0 for not
fighting, 1 for fighting, and 2 for searching. The combat loop fights only the player, so
`akTarget` is the player while the actor fights, and `None` otherwise. Which events an instance
handles is remembered until it retires, so the frame does not resolve the script chain again.

## Item events

Each frame reads the inventory writes in the world-state journal since the last frame. For each
holder with scripts, the old and new inventory give a count change per item and the equip changes:

- A count that went up queues `OnItemAdded(akBaseItem, aiItemCount, akItemReference,
  akSourceContainer)`. A count that went down queues `OnItemRemoved` with `akDestContainer` last.
- An item that became equipped queues `OnObjectEquipped(akBaseObject, akReference)`, and one that
  stopped queues `OnObjectUnequipped`.

A transfer writes the source and then the destination, next to each other in the journal. When a
neighbouring write moved the same count of the item the other way, its holder is the container
argument. Otherwise the container is `None`. `akItemReference` is always `None`, because inventory
items are counts, not references. A holder's first write has no old value in the journal, so the
plugin inventory stands in for it.

`AddInventoryEventFilter` stores a filter in the holder's script state, one per script and form, so
it survives a save. A script with a filter hears `OnItemAdded` and `OnItemRemoved` only for an item
the filter names, directly or through a form list. A load moves the journal cursor to the end, so
restoring inventories is not read as item moves.

## Reference events

The same journal read gives three more events on a reference's scripts:

- A change of the open flag queues `OnOpen(akActionRef)` or `OnClose(akActionRef)`. The action
  reference is the last activator, or `None`.
- A change of the locked flag queues `OnLockStateChanged()`. A new lock level alone sends nothing.
- A take adds the item to the taker and then deletes the reference. A deletion right after an
  inventory write that added the reference's base object queues
  `OnContainerChanged(akNewContainer, akOldContainer)`, with the taker and `None`.

Sources: the Creation Kit wiki pages
[OnOpen](https://ck.uesp.net/wiki/OnOpen_-_ObjectReference),
[OnLockStateChanged](https://ck.uesp.net/wiki/OnLockStateChanged_-_ObjectReference), and
[OnContainerChanged](https://ck.uesp.net/wiki/OnContainerChanged_-_ObjectReference).

An item inside an inventory is a count, not a reference, so it has no script instance. The game
keeps the picked-up reference and its script alive in the container. OpenSky retires the instance
when the cell detaches, so a later drop, equip, or second move sends nothing.

## Script state in a save

Instance states are sorted by key, and variables by script and name, so an unchanged runtime saves
the same bytes. A restore makes missing instances from the library, so it works before any cell
attaches. The bytes are the `PSCR` chunk ([save chunks](../formats/opensky-save-world-chunks.md)).

Loading restores Papyrus last, after the world state and the game clock. The world state restore
only queues rebuilds, and those rebuilds read the fired `OnInit` set. Restoring that set first is
what stops every script running `OnInit` again on load.

### Calls that wait

A save also keeps every script call that waits: a call inside `Utility.Wait`, a call that
waits for a quest to start, and a call whose turn has not come yet. They are the `PCAL` chunk.
For each call the save holds its stack of functions, the place in each function, and the
values of each function's variables. After the load the call goes on from the same place.

Example: a script calls `Utility.Wait(10)` and the player saves 4 seconds later. After the
load the script goes on 6 seconds later, at the line after the wait.

- A function is found again by its script's name and its place in the script. When the
  script's file changed between the save and the load, the call is dropped and counted as
  `unrestorableSaveCall`.
- A wait on a timer keeps the time it had left. A wait on a quest's start or on a stage's
  fragments is answered when that start or stage ends in the new session.
- Any other wait, such as one on an animation or on a moving reference, is not kept. The
  call goes on at the next step, and the function it waited in answers with the default of
  its return type: `None`, `False`, 0, or an empty string.
- An object in a variable is saved as what it stands for: a script instance, a reference or
  form, or a quest alias. An array is saved once, so two variables that shared it share it
  again.
- A call whose script is not loaded yet waits until the library has read the script.
- A load drops the calls of the session it replaces.

## Lazy script library

Decoding every `.pex` in an install costs far more than a session uses. The library asks a provider
for a script the first time an attach needs it. A script loads with its ancestors, so an inherited
native is found under the script that declares it. Every failure is remembered, so a missing or
broken script is not decoded again on every attach. The app builds the provider over the
[virtual file system](../formats/vfs.md) and the same [form ID resolver](../formats/formid.md) the cells
used. A scene with no file system gets no VM, rather than a VM with an empty library.

## Stated simplifications

- Objects and arrays in a script's own variables are not saved. They save as `None` and restore
  to the compiled default. The variables of a waiting call do keep them.
- A waiting call of a magic effect's script is not saved. A load attaches the effect's script
  again and starts it anew.
- A saved call keeps an object of a kind with no place in the world, such as a sound instance,
  as `None`.
- A persistent reference's instances are never retired, not even by a world space change.
- Only the player gets `OnLocationChange`. In the game, every actor's scripts get it when that actor
  moves to another location.
- A reference in an unloaded cell gets its scripts when a script first casts it to one of them or
  uses a member through a variable of that type. It keeps them, and its cell's later attach fires
  no second `OnInit`. In the game, a persistent reference has its scripts from the first load.
- A reference that first appears in a rebuilt cell gets `OnInit` but no `OnCellAttach` or `OnLoad`,
  because the cell did not attach again.
- The fired `OnInit` set outlives retirement. A reference that leaves and comes back gets fresh
  defaults and no second `OnInit`.
- A latent call whose instance was retired stays in the scheduler and faults when it wakes. This
  keeps retirement cheap instead of scanning the scheduler on every detach.
