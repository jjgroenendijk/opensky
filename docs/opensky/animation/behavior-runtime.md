---
type: Subsystem
title: Behavior graph runtime
description: Running a decoded Havok Behavior graph with no renderer - the instance model, the fixed update order, the output contract, the coverage tally, and the choices made where no source says what Havok does.
tags: [engine, animation, havok, hkx, behavior, locomotion]
---

# Behavior graph runtime

The game's rules for a behavior graph are on [the Skyrim
page](../../skyrim/animation/behavior-runtime.md). The runtime makes the decoded objects run,
stepped with no renderer and in a fixed order, so two runs with the same input give the same result.

The code lives in `src/Sources/OpenSkyBehavior/`, apart from the format parsers in
`src/Sources/OpenSkyFormatsAnimation/HKX/`. Decoding a file and running a graph are different jobs,
and
they fail in different ways.

## Instance model

One instance is one running graph. It holds a root generator, the graph data, a source that finds a
decoded object by its pointer target, a skeleton, and a clip source.

Nothing is global. Two instances over the same decoded file share the read-only decode and nothing
else: no variables, no events, and no node state. The first-person graph runs beside the
third-person one this way.

The engine's object source decodes on demand. A test gives a table of decoded values built in code.
So the runtime's tests need no packfile bytes. The byte layouts are covered by the decode tests.

In the app, the clip source reads clips on the shared play-time worker. A clip it has not read yet
is "loading", not missing. When the graph is built, it holds the clips its start states reach, and
its first update waits for them. Those are the clip generators below each state machine's start
state, through behavior references too. After that the graph never waits as a whole: a clip that
still loads plays as an [empty clip](../../skyrim/animation/clip-loading.md), and the other clips go
on ([loading](behavior-clips.md#loading)).

The state of each node (clip time, cycle count, timer, running flag) is keyed by the node's pointer
target, not by its path in the tree. A behavior graph shares nodes: one bone weight array or one
transition effect can have many parents. Havok keys node state the same way.

## Update order

One update always runs these steps:

1. Every event raised since the last update, from outside too, becomes the active event set. An
   event raised during this walk is not visible to it.
2. The generator tree is walked depth first from the root, with children in the order the class
   declares them. A node's bindings are applied just before it runs.
3. Nodes reached last update but not this one are deactivated, in packfile order (section, then
   offset).
4. While a running node waits for an event that steps 2 and 3 raised, the root graph walks the tree
   again with no time going by, at most 5 times. These are the passes of
   [the order of events](../../skyrim/animation/behavior-runtime.md#the-order-of-events). When no
   node waits for the rest, no walk is needed.
5. The events of all walks are returned, each once.

The travel comes from the first walk and the pose from the last. A modifier runs in each walk, so an
event it raised in this update already is dropped in the later ones. Packfile order in step 3 keeps
the events of a deactivation in the same order on every run.

A node becomes active the first update it is reached, and inactive the first update it is not. A
depth limit of 64 stops a cyclic graph and is counted, not recursed into.

## Variables

Words are stored as raw `i32` values, so a round trip is exact, and a declared type the runtime does
not know still reads and writes without loss. Reads and writes convert to the declared type instead
of failing. A binding names a member whose type is fixed, but the author chose the variable's type.
Callers use names. `hkbVariableBindingSet` uses indexes. Both work.

## Events

Events are also positional: index, name, and flags. A raised event waits for the next pass. The
waiting queue holds at most 256 and drops the oldest first. So a modifier that raises an event every
update, with nothing reading it, cannot grow the queue without end.

## Bindings

`fOffsetVariable`. The decoders name fields after the Havok members, which do have it. So a leading
`m_` is removed from both sides before lookup. This was measured: an early version resolved every
binding and then looked each one up under the wrong key.

A binding that cannot be applied is counted, not guessed. Examples: a variable index out of
range, a bit index past 32, or an empty path that binds the whole object.

## Pose matching

- The live pose is what the engine passes as the physics pose, or else the pose the graph showed
  last.

## Mirrored clips

A character file without the mirror info plays the clip unmirrored, and that is counted.

## Modifiers

`BSLimbIKModifier`, `BSTweenerModifier`, and `BSPassByTargetTriggerModifier` read world positions
from the character context the engine sets before each update. `hkbKeyframeBonesModifier`,
`hkbGetUpModifier`, and `hkbFootIkControlsModifier` hand their data to physics through
`BehaviorPhysicsRequests`. An event name the graph does not declare, such as `SoundPlay.X`, goes to
`unboundEvents`. The expression grammar uses the functions in `BehaviorExpressionFunctions`. Without
a ground probe the ground is flat at that height, so `hkbFootIkModifier` does not change the pose.

## Output

One update returns:

- `bones`: a local transform for every skeleton bone. The root bone stays at its reference pose.
- `rootMotion`: the travel of the clips' reference frames this update, as translation and rotation,
  seen from the frame at the start of the update. It is never applied to `bones`. The character
  controller decides where the character goes ([walk mode](../world/walk-mode.md)). A clip that
  loops inside an update reports the travel to the window end, one full window for each extra loop,
  and the travel from the window start. A clip without a reference frame reports none, however far
  its root bone moves.
- `firedEvents`: every event the update saw, in raise order.
- `time`: seconds of graph time this instance has run.

## The tally

The tally counts what the runtime could not do, like the condition and ActionScript tallies. It has
counters per class and per feature, name tables with a size limit and totals without one, and it
never crashes on something missing. It answers "which Havok Behavior classes does OpenSky still owe
Skyrim?", and the real-data probe ranks it.

Buckets: `unevaluatedGenerators`, `passthroughModifiers`, `unresolvedClips`,
`unappliedBindings`, `undecodableObjects`, and `featureGaps`. The positive side is
`boundMemberPaths` (which member paths the data drives), and the volume counters
`generatorsEvaluated`, `modifiersEvaluated`, and `updatesRun`.

## Choices made without a source

These are guesses, marked as guesses:

- The parametric weights and the shared cycle of a synced blender follow the flag names and the
  runtime members in the class reflection data, not a description of Havok's maths
  ([parametric blend](../../skyrim/animation/behavior-clips.md#parametric-blend)). That only the
  leader of a synced blender raises annotations is also a choice; authored triggers still fire
  from every child.
- The pose matching frame has its heading about up removed, so a ragdoll matches whichever way
  it faces. The source does not say whether Havok removes it. The pelvis speed is the live
  pelvis bone's travel per second, in model space.
- The pose matching mode at activation comes from `m_mode`: 0 matches, any other value plays.
- The root bone is bone 0, which is `NPC Root [Root]` in every vanilla rig. The index can be
  configured, but nothing reads it from the character file yet.
- `BSEventEveryNEventsModifier.m_randomizeNumberOfEvents` draws each N from a random source with
  a fixed seed, so two instances stepped the same way give the same events.
- Several Bethesda modifiers have no public description. Their behaviour is read from their
  member names and from how the vanilla graphs bind them: `BSIsActiveModifier` (true while
  running, false after), `BSInterpValueModifier` (moves by `gain` per second),
  `BSSpeedSamplerModifier` (passes `goalSpeed` to `speedOut`), `hkbDampingModifier` (one PID
  step per update), `BSTweenerModifier`, `BSLimbIKModifier`, and the aim axis conventions of the
  look-at and direct-at modifiers.
- A state machine writes its current state ID to `m_syncVariableIndex` when the index names a
  variable, so two machines that share it stay in step
  ([state machines](behavior-state-machines.md)). No source confirms that Havok writes
  it back.
- Transition effect flag bits other than sync are not used. Local decode notes read bit 0 as
  ignore-from-generator, bit 2 as ignore-world-from-model, and bit 3 as ignore-to-generator. No
  independent source confirms that, and each one changes how root motion crosses a blend.

The transition order and the crossfade interrupt rule are also choices, explained on the
[state machines](behavior-state-machines.md) page.

## Probing the install

The real-data probe builds one instance over each of the 35 vanilla player behavior files, third
person and `_1stperson`, loads their clips from the install, and steps each 60 times at 1/30 s with
no input. Every graph must decode fully, reach a generator and a state machine, and produce bones.
The ranked tally is the list of Havok semantics still owed. A second probe raises the locomotion
events `mt_behavior.hkx` declares and checks the state path by the names the file declares. For
example, `moveStart` moves `MT_Default_Behavior` from `MT_Standing_State` to
`MT_LocomotionType_State`, and brings `MT_Locomotion_Behavior`, two levels down, into reach.
