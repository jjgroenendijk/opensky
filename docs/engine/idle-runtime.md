---
type: Engine
title: Idle runtime
description: How OpenSky sends actors to idle markers, picks an idle from the IDLE tree,
  plays its clip, and shows its prop, and where this differs from the game.
tags: [engine, animation, ai]
---

# Idle runtime

An idle is a short animation an actor plays while it waits: leaning on a wall, praying,
sweeping. Each idle is an `IDLE` record. An idle marker (`IDLM`) is a placed object that
lists the idles an actor may play there. The record layouts are in
[Idle records](../formats/idle.md).

The runtime has four parts:

1. Marker claim: which actor goes to which marker.
2. Selection: which idle of the marker plays.
3. Playback: which clip that idle plays.
4. Prop: which object the actor holds while it plays.

## Marker claim

An actor looks for a marker when its current package is a sandbox package, or a package
whose procedure name contains `IdleMarker`. A dead actor does not look.

- The actor takes the nearest marker within 1024 units (about 15 m) that no other actor
  holds. A tie goes to the lower reference. A sandboxing actor looks in its package's place
  instead, a cylinder whose height comes from `fSandboxCylinderBottom` and
  `fSandboxCylinderTop` ([sandbox](sandbox.md)).
- The actor walks to the marker through the normal move command. A marker it cannot reach
  is skipped for that actor, so it does not retry every frame.
- The actor has arrived when it stands within `fAIMarkerDestinationRadius` (50 units) of the
  marker.
- Once it stops walking, the actor turns on the spot to the marker's facing, the Z rotation of
  the marker reference. Its first idle there starts when it faces within 1 degree. The game uses
  the same rule; furniture uses 10 degrees and a heading marker 5 (clean-room read of
  `SkyrimSE.exe`, 2026-11-07).
- The actor lets go of the marker when it dies, leaves the loaded cells, or changes to a
  package that does not use markers. A playing idle finishes first.
- A sandboxing actor also lets go when its activity time runs out. Its idle stops at once.

## Selection

The marker's `IDLA` list is the list of candidates.

- Flag 0x01 (run in sequence) tries the entries in order, starting after the last one that
  played, and plays the first that passes. Without it, every entry is tested and one of
  the passing entries is picked at random.
- Flag 0x04 (do once) skips an idle this actor already played at this marker.
- A candidate plays only when its conditions pass for the actor. A candidate with children
  in the `IDLE` tree hands over to its first passing child, in sibling order. It plays
  itself only when no child passes.
- A candidate without an animation event (`ENAM`) never plays itself.

Every candidate gets a verdict in the trace: chosen, passed, failed (with the name of the first
failing condition function), not reached, already played, or no animation.

A flying dragon's landing and take-off path builders read the tree another way. They collect
every passing idle with an event, depth first, and predict each one's clips with the graph's
blend weights instead of the first clip generator ([dragon landing](dragon-landing.md#candidates)).

The next pick happens after the longer of the clip time and the marker timer (`IDLT`),
and at least one second later, plus `fAIIdleWaitTime` (0.1 seconds).

## Package idles

A package can list idles of its own (`IDLF`, `IDLT`, `IDLA`, [packages](../formats/packages.md)).
An actor that has no marker and stands still in that package plays from the list, with the same
rules as a marker list: flag 0x01 plays in sequence, 0x04 plays each idle once, and the next pick
waits for the timer. A scene's package action plays its idles this way. When the actor walks off
or its package changes, the list stops; a playing idle finishes first.

## Playback

An `IDLE` names a behavior file (`DNAM`), or takes its nearest ancestor's
([IDLE](../formats/idle.md#idle)), and an animation event (`ENAM`). An NPC that runs its own
graph ([actor graphs](actor-graphs.md)) gets the event, and the graph plays the idle.
For an actor without a running graph, such as one past the graph distance, OpenSky resolves
the clip statically:

1. Open the behavior file and its project folder, for example
   `meshes\actors\character\behaviors\0_master.hkx`.
2. Find the transition that the event fires. When the transition target is a nested state
   (transition flag 0x2000), use the first state machine below that state. A wrapper
   generator can sit between the state and the state machine.
3. Take the first clip generator below the target state. A state machine on the way enters
   its start state (`m_startStateId`), as a live graph does. A machine with a random start
   (`m_startStateMode` 2) enters a state picked by the states' `m_probability`, from a roll
   made when the idle is chosen. A manual selector runs the child its authored
   `m_selectedGeneratorIndex` names. The clip path is relative to the
   project folder (`meshes\actors\character\`). Paired idles use `..\` in the path, which
   is resolved before the lookup.
4. When that clip plays once, and one of its clip triggers fires a transition of its own state,
   the clip of the next state follows. The chain stops at a clip that loops, or after four clips.

OpenSky remembers the state where the chain ended for each actor. The actor's next idle event
is looked up there first: a transition of that state, then a wildcard of its machine. Only when
neither takes the event does the lookup start again from the root. This matters because one event
can lead to different clips: `IdleExecutionerChop` takes the executioner, the guard, and the
prisoner each to their own chop clip in `mt_behavior.hkx`. The state is forgotten when the idle
ends.

When the event is not in the graph, OpenSky tries a clip named after the event. It tries two
names, relative to the project folder:

1. `Animations\<event>.hkx`. For example, `IdlePray` plays `Animations\IdlePray.hkx`.
2. `Animations\male\MT_<stem>.hkx`, where the stem is the event without a trailing `Trans`.
   `idlebehavior.hkx` has a state and a clip of that name for each such event. For example,
   `idle_A_sway_fastTrans` of the drunk marker plays `Animations\male\MT_idle_A_sway_fast.hkx`.

[WARNING] The second rule is a naming pattern observed on the install, not a confirmed engine
rule. `0_master.hkx` lists these events, but no state machine transition in `0_master.hkx`,
`idlebehavior.hkx`, or `mt_behavior.hkx` fires on them. How the game routes them is unknown.

On the install, 1,034 idles name `0_Master.hkx`. 795 resolve to a clip through the graph, and
213 have no event because they only group other idles. 10 play through the second name rule.
15 still name an event that neither the walk nor a name finds, such as `idle_A_pull_pants`,
`TG05_KnockOut`, and the kill moves. The kill moves still play when a target is given, because
a paired idle goes straight to both actors' graphs ([paired animations](paired-animations.md)).

The loop count comes from the idle's `DATA`: a random count between the loop minimum and
maximum. A zero maximum plays the clip once, unless the clip loops.

### Papyrus `PlayIdle`

`PlayIdle` returns false at once when the actor has no AI process (with the warning "has no AI
process"), is not in high processing, has sit state 1, 2, 4, 5, 6, or 8, is dead or in a
blocking knock state, when the race does not use the idle's tree, or when the idle's own
conditions fail. When the idle's clips must still load, it queues the idle and returns true
before the graph is asked; a graph that then refuses the event reports nothing. Otherwise the
event goes to the graph at once, and `PlayIdle` returns false when no graph takes it. A refused
idle has no other effect, except that a true `bForceIdleStop` graph variable stops the current
idle first.

A clip generator's `m_mode` says how its clip plays: 0 once, 1 in a loop, 3 back and forth
(`hkbClipGenerator` playback modes). A state whose clip loops does not end on its own in the game; it
holds until an event leaves it. So an idle whose clip loops and whose `DATA` gives no loop count
holds until another idle replaces it. The cart seat idles work this way: every seat and sway state
of the `Cart` machine in `0_master.hkx` loops, and every exit state plays once (read on the install).
A held idle sends its clip's annotations on every loop. When another idle replaces it, its state's
exit events fire. At a marker, the next pick comes after the marker timer, or one second.

A clip's annotations become animation events. Each annotation is a time and a name, such as
`CartExit`, and it fires once per loop at that time. An annotation past the end of the last loop
does not fire. A script that called `RegisterForAnimationEvent` on the actor gets
`OnAnimationEvent` with the name.

A clip generator's triggers (`hkbClipTriggerArray`) become animation events too, at their time in
the clip. A time marked "relative to end of clip" counts back from the end. A trigger that copies
an annotation (`m_isAnnotation`) is skipped, because the annotation already fires. Example from the
install: `AOExecutioneeChop.hkx` is 20 s long and raises `Decapitate` 8.161 s and `KillActor`
3.394 s before its end.

`KillActor` and `ExitCartEnd` act the same whether the idle runtime or the actor's own behaviour
graph raises them. A seated executionee plays its chop clip in its graph, so the graph raises it.

`KillActor` kills the actor that plays the clip. When that actor plays a paired idle, the other
actor of the pair is the killer; otherwise there is none. A killer who is a player teammate counts
as the player. The kill is an ordinary one, with damage 0 and the death event on. It does nothing
to a dead actor, and the protected and essential rules apply. The death clip plays, and the body
goes to ragdoll after the longer of the game setting `fDyingTimer` and that clip. The crime check
runs. The kill goes through a queue and lands in the same frame or the next.

`Decapitate` does not kill. It equips the race's decapitation armour for the actor's sex, marks the
actor as decapitated, and cuts the head ([decapitation](ragdoll.md#decapitation)). It does
nothing at all, with no armour, no mark, and no cut, in these cases:

- the head is already cut;
- the race's `DNAM` names no armour for the actor's sex. There is no fallback to the other
  sex, so a female `DremoraRace` actor is never cut;
- no armature of that armour fits the race. An armature fits when its race or one of its
  additional races is the race's armour race (`RNAM`), or the race itself when it has no
  `RNAM`. `SnowElfRace` and `ManakinRace` name `DecapitatedHead`, but no armature fits them;
- the fitting armature has no model for the actor's sex. A female armature with no female
  model uses the male one.

The event does not test whether the actor is dead, does not read the race's body part data,
and does not read a perk. `bDisableAllGore:General` blocks only the visible cut: the armour
and the mark still happen.

OpenSky cuts the head of the living actor at the event, and the death that follows keeps the
cut.

After an idle stops, the actor holds its idle state for 1 s before another idle starts.

The state the idle's event leads to can also send events: its enter notify events fire when the
idle starts, and its exit notify events when it ends. The cart exit states send `ExitCartEnd`
this way; no clip annotation carries it.

An idle that holds can start while the actor's graph is not running yet, for example in the
frames after its cell loads. OpenSky then plays the clip statically. Once the graph runs, the
held idle's event goes to the graph and the static clip ends, so the graph is in the idle's
state when the next event arrives. Without this, the prisoner on the cart would never reach its
seat state, and the later `IdleExecutionerChop` would find no transition.

The player can play an idle too, such as the cart seat and the cart exit in `MQ101`. OpenSky
raises the idle's event on the player's own behavior graph, which poses the body. It also loads the
clip, against the character skeleton, to time the idle's events.

## Furniture

When a package seats an actor on a furniture marker, the actor picks an entry idle from the tree
under the `ActionActivate` action (`AACT`). The tree's conditions read the seat through these
functions ([Condition functions](condition-functions.md#furniture)):

- `GetSitting` is 2 (getting ready to sit) while the idle is picked, and 3 once it plays. It never
  answers 1: the raw states 1 and 2 both read 2, and every bed state reads 0. When the actor gets up
  it reads 4, the same tree picks the exit idle, such as `ExitChair`, and the actor reads 4 until
  that clip ends, then 0. With no exit idle it reads 4 for one second.
- `IsFurnitureAnimType` is the recorded furniture's animation type from its `MNAM` flags: 1 sit,
  2 lie down, 4 lean. It reads the furniture before the actor sits, too.
- `IsFurnitureEntryType` is the one entry the actor uses. It is the allowed side of the marker
  that faces the actor most; "up" counts only when no side is allowed.
- The furniture reference is the Target. The executioner tree runs
  `HasKeyword FurnitureExecutioner` on the Target, and only the block has that keyword.
- The tree mixes idles of other graphs, such as the lever's `PlayerLeverActivate`. An idle
  plays only on the graph whose project folder holds its file. The actor's project is the folder
  above its skeleton's assets folder, so `character assets female\` is a human too.

Example: on the chopping block, the prisoner's chain is `ActivateRootChar` > `Chair` >
`ExecutioneeRoot` > `IdleExecutioneeIdle`. Its event enters the executionee machine, which plays
`AOExecutioneeEnter.hkx` and then holds `AOExecutioneeIdle.hkx`. When the package lets the actor
stand up, the tree's exit branch plays.

[WARNING] The entry side rule is OpenSky's reading. The game's choice of entry is not documented.

## Dependents

`AddDependentAnimatedObjectReference` makes one actor a dependent of another. A dependent takes
every idle its owner is told to play, from the state its own graph is in. The chopping block
script adds the executioner and the guard to the prisoner, then plays the chop idle on the
prisoner alone, and the three machines each have a transition on that event. Bethesda documents
no rule; this is OpenSky's reading of the script and the graph.

## Prop

A prop is a held object, such as a broom or a tankard. It is an `ANIO` record.

- The behavior graph sends an `AnimObjDraw` event with a string payload while the idle
  plays. The payload is the editor ID of the `ANIO`. OpenSky collects the payloads of the
  `HKBStringEventPayload` objects below the target state, and of the events the state
  sends as it is entered. The headsman's `Executioner_State` in `MT_Behavior.hkx` is the
  second kind: it sends `AnimObjDraw` with `AnimObjectExecutionerAxe` on enter.
- The `ANIO` mesh holds a `NiStringExtraData` named `Prn`. Its value is the bone the prop
  rides on, such as `AnimObjectR` or `NPC R Hand [RHnd]`
  ([NIF](../formats/nif.md#nistringextradata)). A value without the bone's tag, such as
  `NPC R Hand`, takes the skeleton bone whose name starts with it.
- A clip can name an `ANIO` in its own annotations instead, as `AnimObjDraw.<editor ID>`. The
  object shows when the annotation passes, and leaves at its unload event
  ([animation objects](animation-events.md#animation-objects)).

On the install, 48 idles of `0_Master.hkx` show a prop. The lute does not: its prop event is
outside its target state, so OpenSky shows no lute.

A prop is not part of the cell build. The model loads once on the build queue, because the mesh
library may only run there, and stays cached. The streamer then draws it beside the cell scene,
at the actor's build position, posed by the actor's own animation. So starting or ending an idle
changes only that actor's draw list and rebuilds no cell. When the actor's cell is rebuilt for
another reason, the actor gets a new animation object, and the next drawn scene binds the prop to
it.

## What a save keeps

The game saves each loaded reference's animation part: for each behaviour graph, the project name
and the graph's state. A reference whose model is not loaded keeps the animation part it had in
the save. An actor near the player also saves the idle it plays and the idle's target. On load
the game plays that idle again on the target
([actor process data](../formats/ess-actor-process.md#high-block)).

The save keeps the furniture an actor uses, with its marker index, and the sit or bed state. On
load, an actor that sits or lies in bed but has no marker index stands up. The animation part
ends with the body-slot data, first in third person, then in first person, or a 0 when the two
are the same ([ESS change forms](../formats/ess-change-forms.md#references)).

## Differences from the game

- Papyrus `PlayIdle` ignores the idle's conditions and returns true whenever the idle plays;
  it applies none of the refusals in [Papyrus `PlayIdle`](#papyrus-playidle).
- An actor without a running graph, such as one past the graph distance, gets its clip and prop
  statically through the graph ([playback](#playback)). The random roll has 12 steps, so a state
  whose share is below one twelfth may never play. A selector bound to a variable always plays
  its authored child, and a transition that waits for a condition or a variable is taken at once.
  An actor that runs its own graph plays the idle as the game does.
- A save keeps the idle each actor plays and its target, but not the graph state. A load
  plays the idle again from its start once the actor is loaded. A paired idle is not kept.
