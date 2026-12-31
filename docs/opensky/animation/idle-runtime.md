---
type: Subsystem
title: Idle runtime
description: How OpenSky sends actors to idle markers, plays an idle's clip when no graph runs, and draws its
  prop.
tags: [engine, animation, ai]
---

# Idle runtime

The game's rules for idles are on [the Skyrim page](../../skyrim/animation/idle-runtime.md).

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
  `fSandboxCylinderTop` ([sandbox](../ai/sandbox.md)).
- The actor walks to the marker through the normal move command. A marker it cannot reach
  is skipped for that actor, so it does not retry every frame.
- The walk ends at the exact place of the marker, facing its way. The actor has arrived when the
  walk is over and it stands within `fAIMarkerDestinationRadius` (50 units) of the marker. An actor
  that already stands that near does not walk.
- Once it stops walking, the actor turns on the spot to the marker's facing, the Z rotation of
  its reference.
- The actor lets go of the marker when it dies, leaves the loaded cells, or changes to a
  package that does not use markers. A playing idle finishes first.
- A sandboxing actor also lets go when its activity time runs out. Its idle stops at once.

## Selection

Every candidate gets a verdict in the trace: chosen, passed, failed (with the name of the first
failing condition function), not reached, already played, or no animation.

## Playback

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
   made when the idle is chosen. A manual selector runs the child that the initial value of its
   bound variable names, or else its authored `m_selectedGeneratorIndex`. The clip path is
   relative to the
   project folder (`meshes\actors\character\`). Paired idles use `..\` in the path, which
   is resolved before the lookup.
4. When that clip plays once, and one of its clip triggers fires a transition of its own state,
   the clip of the next state follows. The chain stops at a clip that loops, at a transition
   that waits for a condition (no graph can test it, so the clip holds), or after four clips.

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

`KillActor` and `ExitCartEnd` act the same whether the idle runtime or the actor's own behaviour
graph raises them. A seated executionee plays its chop clip in its graph, so the graph raises it.

OpenSky cuts the head of the living actor at the event, and the death that follows keeps the
cut.

An idle that holds can start while the actor's graph is not running yet, for example in the
frames after its cell loads. OpenSky then plays the clip statically. Once the graph runs, the
held idle's event goes to the graph and the static clip ends, so the graph is in the idle's
state when the next event arrives. Without this, the prisoner on the cart would never reach its
seat state, and the later `IdleExecutionerChop` would find no transition.

The player can play an idle too, such as the cart seat and the cart exit in `MQ101`. OpenSky
raises the idle's event on the player's own behavior graph, which poses the body. It also loads the
clip, against the character skeleton, to time the idle's events.

## Furniture

[WARNING] The entry side rule is OpenSky's reading. The game's choice of entry is not documented.

## Dependents

Bethesda documents no rule for the dependent; this is OpenSky's reading of the script and the graph.

## Prop

The rules are on [the Skyrim page](../../skyrim/animation/animation-events.md#animation-objects).
An actor that runs its own graph gets its props from the events the graph sends, so the idle that
plays has no part in it.

An actor without a graph plays the clip alone. Then the idle stands in for the graph: it loads and
shows the first `ANIO` that the payloads below the target state, or its enter events, name. It also
hears the clip's annotations. These props go when the idle ends, because no graph sends their
unload event. OpenSky takes the bone from the `Prn` value, and a value without the bone's tag, such
as `NPC R Hand`, takes the skeleton bone whose name starts with it.

A prop is not part of the cell build. The model loads once on the build queue, because the mesh
library may only run there, and stays cached. The streamer then draws it beside the cell scene,
at the actor's build position, posed by the actor's own animation. So starting or ending an idle
changes only that actor's draw list and rebuilds no cell. When the actor's cell is rebuilt for
another reason, the actor gets a new animation object, and the next drawn scene binds the prop to
it.
