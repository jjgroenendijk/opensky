---
type: Subsystem
title: Behavior clips and blending
description: "How OpenSky samples and loads clips, writes weapAdj, orders pose mixes, and joins referenced behaviour files."
tags: [engine, animation, havok, hkx, behavior]
---

# Behavior clips and blending

The game's rules are on [the Skyrim page](../../skyrim/animation/behavior-clips.md).

## Clips

`BehaviorClipTravel` holds the way one update took through a clip, as stretches between the loops
or turns. A trigger or an annotation is raised once for each stretch that passes it. A stretch
counts its earlier time and not its later one. At a loop, a turn, or the end of a play-once clip,
the end counts too. `BehaviorPingPongStep` makes the stretches of a ping-pong clip (mode 3).

A clip that plays backwards in another mode raises nothing.

`HKBClipGenerator` names the flags that change this. `skipsAnnotations` (0x10) leaves only the
authored triggers, also for the sync points. `BehaviorEventQueue.silentIDs` holds the events no clip
raises. `continuesMotion` (0x1) gives an ended play-once clip the travel of
`BehaviorClipPlay.pieceAfterEnd`.

A blender with `m_subtractLastChild` returns an additive pose: the change from its last child to the
blend of the others. OpenSky reads no float tracks here.

Sampling goes through the spline animation decoder, behind a clip interface, so the runtime does
not care who loads the bytes.

## Loading

When the game loads and frees a clip is on [the Skyrim
page](../../skyrim/animation/clip-loading.md).

A `BehaviorClipHold` keeps one clip loaded. A running clip generator holds its clip, and a
`BehaviorClipSet` holds clips that will play soon. The clean-up of `InstallBehaviorClipSource` frees
a clip that nothing else holds any more. So there is no limit on the number of clips, and no list of
the clips in use to keep correct.

`ProjectClipSets` finds the sets of one project, and `ActorClipSets` holds those of one graph: the
base set, the weapon set, the set of the idle, and the sets asked for ahead (`AheadUse`). It keeps
back a write of a hand type, and the event that plays the equip clip, until the new set is there.
This happens inside `BehaviorGraphInstance.setVariable` and `raiseEvent`, so no caller has to know
that a change waits. The two graphs of the player are companions: each waits for the clips of both.

A graph also holds the clips its start states reach (`holdStartClips`). Its updates return no bones
until they are loaded, so the caller keeps what it draws instead of the rest pose. An object has no
clip sets, so this is its only wait.

`state actors --detailed` and `state player` list the sets a graph holds in `clipSets`.

## Clip synchronization

The game's rule is on [the Skyrim
page](../../skyrim/animation/behavior-clips.md#clip-synchronization). A synced blender's leader
publishes its phase and, when all active children share sync points, its place between two of them.
A follower that holds those points takes the same place between its own; any other follows the
phase. `BehaviorClipSyncPoints` keeps its times in the clip's own seconds, not divided by the speed.
A ping-pong clip on its way back stands past the end there.

## Body-weight layer

The engine writes `weapAdj`: the actor's weight divided by 100. The range 0 to 1 is OpenSky's
reading of the expression, which crosses over at 0.5, the default weight of 50. No source states
it. `openskycli game state actors` shows all three values under `graph.bodyWeight`.

A probe compared the two add orders on these clips on 2026-10-28. It added each clip at full
weight to the first frame of `mt_idle.hkx`. Then it measured how far the left arm's change differs
from the mirrored right arm's change. Neither order was clearly more symmetric, and on the
reference pose both orders gave the same result. So OpenSky keeps `base * change`, the bone's own
frame.

The table's distances are for the first frame of `mt_idle.hkx`. On the character graph's standing
pose the layers move the hands less, because the arm hangs differently and the elbow turn takes
back part of the forearm's move. A run of the Nord graph standing still, measured in the model
frame, gave these moves from weight 0 to weight 100:

| Bone | Outward move |
| --- | --- |
| Left forearm | 3.8 units |
| Left hand | 1.5 units |
| Right hand | 2.7 units |

The gap between the hands grew from 40.5 to 44.9 units. The graph set `bodyMorphWeight` to 1 at
weight 0 and `bodyMorphMuscular` to 1 at weight 100, as the expression gives.

## Behavior references

A reference is resolved by name. The engine reads the file from the archives. A test uses a table
built in code. The referenced file becomes its own instance over its own decode, with the parent's
skeleton and clip source. It has its own variables, events, and node state, like Havok's
`hkbBehaviorGraph`.

The two instances are joined only by names:

- Before every child update, the child takes each variable that it declares from the nearest graph
  above it that declares the name. The file between need not declare it: `bWantCastRight` passes
  from `0_master.hkx` through `1hm_behavior.hkx` to `magicbehavior.hkx`.
- Each variable the child writes in its update, or as its reference stops, goes to the nearest
  graph above it that declares the name. So `IsEquipping`, written in `weapequip.hkx`, reaches the
  engine. The root keeps the value of a name that only referenced files declare, once something
  sets it. Until then each such file has its own first value.
- A read by name that the root has no value for is answered by the first running child that
  declares it, such as `bIsSynced` or `IsAttackReady`.
- An event that a graph on the way does not declare still passes, by name. A referenced file counts
  whether its graph has run yet or not: `crossbowAttackStart` is declared only in
  `1hm_behavior.hkx`, and it is a known event before the player first draws a weapon.
- The child's synchronized mark and paired clips are the parent's too, so `state paired` and the
  partner's move see a kill move that plays in `1hm_behavior.hkx`.
- Events pass both ways, once in each direction. The parent's active set is raised on the child
  before its update. What the child's own nodes raised during its update is raised on the parent,
  and seen on the parent's next update. The pull reads the child's waiting queue, not the active
  set its update returned, and the push skips names just pulled from that child.
- The child's active states are added after the parent's, so the published state path runs through
  the reference.
- A reference reached twice in one parent update runs once. Otherwise its clock would advance twice
  and run fast.
- The same holds for any node inside one graph. `mt_behavior.hkx` uses one locomotion machine in
  three places: the body and the two carry-arm layers. Each update runs that machine once, and the
  other parents reuse its pose. Run once per parent, the walk played three times too fast and fired
  each `FootLeft` and `FootRight` three times as often. A held cyclic-blend copy is the exception:
  it runs the live blender's nodes again on its own states.
- A reference that is no longer reached deactivates its child, as any Havok node does. The next
  reach enters every machine of the child at its start state. `1hm_behavior.hkx` needs this: its
  readied machine picks the bow or the sword stance from `iLeftHandType` only as it enters.
- A child that references one of its own parents is refused by name. Mod data can contain cycles.
  Refusing by name, not by depth, keeps a legal deep nesting working.
The event rule matters. The active set already holds everything the parent pushed in on the previous
update. Raising it back made every crossing event bounce between the graphs forever. The vanilla
player graph re-fired `moveStart` and `IdleStop` on all 120 steps of a walked second, which filled
the bounded event queue and pushed the real footstep tags out.

Lookup uses the file name alone, ignoring case, in the folder the root file came from. So the
first-person set under `meshes\actors\character\_1stperson\behaviors\` and the third-person set
stay apart without either being named. A name no source can supply counts one
`unresolvedBehaviorReference`.
