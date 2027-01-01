---
type: Game Behaviour
title: Behavior graph runtime
description: What a Havok Behavior graph does when it runs - variables, events, bindings, generators, modifiers, pose matching, mirrored clips, and clip travel.
tags: [engine, animation, havok, hkx, behavior, locomotion]
---

# Behavior graph runtime

A behavior graph is Havok's animation state machine. The decoded objects are on the
[HKX behavior graph objects](../formats/hkx-behavior.md) and
[HKX behavior nodes](../formats/hkx-behavior-nodes.md) pages. The game runs them: variables,
events, bindings, clips, blends, and state machines.

Related pages:

- [Behavior state machines](behavior-state-machines.md): states, transitions, conditions,
  and crossfades.
- [Behavior clips and blending](behavior-clips.md): clip time, triggers, synchronization,
  pose blending, and behavior references.
- [Locomotion graph](locomotion-graph.md): the variables and events the player's movement
  writes.
- [First person](../camera/first-person.md): the second graph that drives the arms.

## Variables

Variables are seeded from `hkbBehaviorGraphData`: the type from `m_variableInfos`, the name from
`m_stringData.m_variableNames`, and the start value from `m_variableInitialValues`. Bool, int, and
real use the word list. A real is its float bit pattern stored in an `i32`. Vector and quaternion
use the quad list.

## Events

Events are also positional: index, name, and flags.

### The order of events

An event the game sends, such as `bowAttackStart`, does not wait. The graph handles it at once, and
the game learns at once whether the graph took it. The exit and enter events of a transition it
starts wait for the next update.

One update of the graph does this:

1. Every active node updates, children before parents. Clips, modifiers, and machines put the
   events they raise in a queue.
2. The queue is handled in passes. A pass takes the events that are in the queue at its start. The
   same event with the same payload counts once. Each event goes to the active nodes, and the set of
   active nodes is worked out again after an event that changed a state.
   A pass takes transitions, and it activates and deactivates nodes, but it updates no node. So the
   clips, modifiers, and nested machines of a state that a pass enters get their first update in
   the next update of the graph.
3. Events raised during a pass, such as the enter events of a new state, are handled in the next
   pass of the same update. There are at most 5 passes. Events left after the fifth are lost, and
   nobody hears them.
4. The sounds, the scripts, and the game hear the events when all graphs of the actor are done.

So an event is handled in the update that raised it, before any later request of the game.

When a state changes, the new nodes activate first, and then the old nodes deactivate. When two of
them write the same variable, the old node wins for that moment. A node that stays active writes its
outputs again after its next update. A node that leaves the active list loses its memory, such as
the time of a timer.

Example: `WeapEquip_Out` ends the bow's equip state. The ready state that follows raises
`attackStop` when it is entered, and `attackStop` ends a bow draw. Both are handled in the same
update. The draw that the actor asks for next is not touched by them.

A name, of an event or a variable, matches without case. The game shows this: the vanilla
`trapbase` script raises `loop` and `reset` on the swinging blade graph, which declares `Loop` and
`Reset`, and the blade swings.

## Bindings

A `hkbVariableBindingSet` maps a member path on a node to a variable index. Writing a graph variable
changes a node field. The binding at `m_indexOfBindingToEnable` writes the node's enable flag.

Bindings are copied only into nodes in the active-node list; a node that is not active gets
nothing. The copies happen once per graph update before the nodes update, when a node activates,
before each node's generate step (with output bindings copied back after it, in reverse), and
before and after a modifier's activate, update, and deactivate. A binding is skipped when:

- its member path did not resolve;
- its variable index, mapped through the graph's and the character's variable maps, is -1;
- it reads a character property that the character file does not hold, or the character has no
  properties;
- its direction does not match: input bindings are only copied in, output bindings only out, and
  pointer variables are input only;
- it is a bool with a bit index other than -1 and the member is not an 8-, 16-, or 32-bit integer.
  So an enable flag such as `m_enable` (an `hkBool`) bound with a bit index gets nothing.

A skipped binding writes nothing. The member keeps its authored value, or the last value that was
copied. So a modifier with a skipped enable binding stays on or off as its file says.

When an enable binding changes a bool enable member, the graph rebuilds its active-node list.

Member paths in the vanilla files have no `m_` prefix: `blendParameter`, `startStateId`,
`selectedGeneratorIndex`, `isActive`, `weight`, `fBlendParameter`, `currentStateId`,
`fOffsetVariable`.

Bindings also run the other way. A member that a modifier computes, such as
`BSIsActiveModifier.bIsActive0` or `BSInterpValueModifier.result`, is copied back to its bound
variable after the modifier runs. A bit-addressed binding sets or clears one bit. Without this,
a graph's own state flags never change.

A binding of type 1 reads a character property instead of a graph variable. The index names
a property in the graph's own list, and the value comes from the character file by that name
([character data](../formats/hkx-behavior.md#hkbcharacterdata-and-hkbcharacterstringdata)).
Most vanilla ones bind a blender child's or a bone switch's bone weights. A referenced graph
reads the same character's properties.

The enable binding applies only to modifiers. A modifier that is switched off deactivates once,
which can write its outputs a last time. After that it leaves the pose as it is and writes nothing.
Outputs are also copied out when a node deactivates because its state was left.

## Generators

| Class | What it does |
| --- | --- |
| `hkbClipGenerator` | Plays a clip ([clips](behavior-clips.md)) |
| `hkbBlenderGenerator` | Weighted or parametric blend of its children, masked per bone and optionally synced ([blending](behavior-clips.md)) |
| `hkbManualSelectorGenerator` | Runs the child at `selectedGeneratorIndex`. Out of range gives the reference pose |
| `hkbModifierGenerator` | Runs its child, then its modifier over the result |
| `hkbPoseMatchingGenerator` | Its blender, with weights it sets itself ([pose matching](#pose-matching)) |
| `hkbStateMachine` | See [state machines](behavior-state-machines.md) |
| `BSiStateTaggingGenerator` | Runs its default generator, and reports `m_iStateToSetAs` as the graph's `iState` tag. The highest `m_iPriority` wins ([actor state graph](actor-state-graph.md#drunk-actors)) |
| `BSBoneSwitchGenerator` | Default generator, with each child's pose replacing it on the bones its bone weights cover |
| `BSCyclicBlendTransitionGenerator` | Its blender, with `m_fBlendParameter` as the blender's parameter. `m_EventToFreezeBlendValue` holds the parameter. `m_EventToCrossBlend`, only while held or blending, frees it and crossfades from a copy of the held blender, which keeps running at the held parameter, over `m_fTransitionDuration` with `m_eBlendCurve`. A repeat during the crossfade mirrors its progress: elapsed `e` becomes `d - e` |
| `BSOffsetAnimationGenerator` | Default generator plus the additive offset clip at weight 1. `f` is where `m_fOffsetVariable` sits in the offset range, clamped, and 0 for an empty range. The clip plays at `D/(n-1) + (D - D/(n-1)) f` for duration `D` and `n` frames, and is sampled again only when that time reaches another frame and `f` changed. An offset clip that is not additive adds nothing |
| `hkbReferencePoseGenerator` | The reference pose |
| `BGSGamebryoSequenceGenerator` | Plays a sequence of the object's mesh and gives no bones ([mesh sequences](object-animation.md#mesh-sequences)) |
| `BSSynchronizedClipGenerator` | The wrapped clip, phase-synchronized. Marker alignment is counted |
| `hkbBehaviorReferenceGenerator` | Runs another behavior file ([behavior references](behavior-clips.md)) |

## Bones nobody sets

A clip sets only the bones it has tracks for, and a mesh sequence sets none. The other bones are
"not set", which is not the same as standing in the reference pose:

- A blender divides each bone by the total weight of the children that set it. A child that does not
  set a bone takes no share of it.
- In a transition, a bone that only one side sets has that side's full value from the first frame to
  the last. A bone neither side sets stays not set.
- Bones still not set after the whole graph ran get the skeleton's reference pose.

Example: the state `Open` of the Helgen tower wall blends `open.hkx` and the mesh sequence
`playanim02`, both at weight 1. The wall pieces follow the clip all the way. With a half share for
the sequence they would stop halfway, and the hole would stay half closed.

When a graph goes from a clip to a state with only a mesh sequence, the bones hold the clip's values
during the transition and jump to the reference pose at its end.

## Pose matching

`hkbPoseMatchingGenerator` picks the child whose start pose is closest to the live pose. The
get-up after a ragdoll uses it to choose between getting up from the back and from the front.

- Three bones, `m_rootBoneIndex`, `m_otherBoneIndex`, and `m_anotherBoneIndex`, span a frame:
  the first axis points from root to other, and the third is the normal of the plane with
  another. The indices are ragdoll bones. A ragdoll bone maps to the rig bone of the same name
  without its `Ragdoll_` prefix.
- Each child is sampled once at its start time, which gives its signature. The error of a child
  is `1 - |dot(live, signature)|`, and the lowest error is best. The first update picks the
  best at once.
- After that, the best child must stay best for `(1 - e) m_minSwitchTimeNoError +
  e m_minSwitchTimeFullError`, and the pelvis must move at `m_minSpeedToSwitch` or faster.
- The current child's weight rises by `m_blendSpeed` per second to 1, and the others fall to 0.
  While matching, the children stay at their start. `m_startPlayingEventId` lets them play, and
  `m_startMatchingEventId` matches again and restarts the current clip.

## Mirrored clips

A clip with flag 4 plays mirrored. The character file's `hkbMirroredSkeletonInfo` names each
bone's partner and the mirror axis; `defaultmale.hkx` has the axis (1, 0, 0). With `A` the 180
degree turn about the axis and `M` the model-space reference rotations, the frame change of bone
`b` is `I(b) = conj(M_b) A M_partner(b)`, snapped to the nearest of the 24 axis-aligned
rotations when the dot is 0.9 or more. `I(-1)` is `A`.

The sample of bone `k` goes to `b = partner(k)`: the rotation becomes
`I(parent(b)) q conj(I(b))` (`conj(I(parent(b)))` on the right for an additive clip), the
translation `-I(parent(b)) t`, and the scale stays. Root travel is mirrored with `I(-1)`.

## Clip travel

A clip whose `m_extractedMotion` is an `hkaDefaultAnimatedReferenceFrame` travels by that frame:
samples spread evenly over its duration, each a position and a heading about `m_up`, linear
between samples. It is the only class of reference frame that can move a clip. The three position
numbers and the angle are each mixed linearly; the angle is mixed as a plain number, with no
shortest way. A user-controlled clip sits at `m_cropStartAmountLocalTime` plus
`m_userControlledTimeFraction` of the cropped length; the fraction is clamped to 0 to 1, and
speed, time step, and looping do not apply. A playback speed between -0.001 and 0.001 becomes
0.001, or -0.001 when it is 0 or less.

The gap between two samples is the duration divided by (number of samples - 1). A time below 0
gives the first sample, and a time at or after the duration gives the last one. The scale is
always 1. The travel of one update is the change from the sample at the old time to the sample at
the new time, seen from the old one. It is then multiplied by the character's scale, and a
mirrored clip mirrors it. For example, 5 samples over 2 s lie 0.5 s apart.

When the clip loops, the game joins the part to the end of the window, one full window for each
extra loop, and the part from the start of the window.

A clip gives no travel when it has no frame, when its flag to ignore motion is set (0x20 of the clip
generator's `m_flags`), or when it plays once and has ended. With flag 0x1, a clip that plays once
goes on with its travel after its end
([the rule](behavior-clips.md#clip-triggers-and-annotations)). Flag 0x20 takes away only the travel:
the pose, the time, and the triggers stay. The missing travel still counts in a blend, as zero.

## Modifiers

Event and timer modifiers:

- `hkbModifierList`: its children, in order.
- `hkbEventDrivenModifier`: `m_activateEventId`, `m_deactivateEventId`, and `m_activeByDefault`
  turn the wrapped modifier on and off. The event does so at once, also in a pass.
- `hkbTimerModifier` raises `m_alarmEvent` once for each activation, after `m_alarmTimeSeconds`. `BSTimerModifier`
  does the same, and again every alarm period when `resetAlarm` is set.
- `BSEventOnDeactivateModifier`: raises its event on deactivation.
- `BSEventEveryNEventsModifier`: counts `m_eventToCheckFor` and raises `m_eventToSend` every N.
- `BSEventOnFalseToTrueModifier`: each enabled slot raises its event when its bool rises. Its memory
  starts as false at each activation, so a bool that is already true raises the event at the first
  update. A slot that is off counts as false.
- `hkbEventsFromRangeModifier`: the bands run from `m_lowerBound` through each `m_upperBound`.
  Mode 0 raises the band's event on entry, also when the value is in the band at the first update.
  Mode 1 raises it on every update inside the band.

Variable modifiers, which write their outputs back through the bindings:

- `hkbEvaluateExpressionModifier` runs each statement in order. `var = expr` assigns a variable.
  `event if cond` raises an event by event mode: 0 once for each activation, 1 every update the
  condition holds, 2 when it turns true, 3 every update after it first held. A condition holds
  above 0. One that holds at the first update counts as turning true. The grammar has numbers, variables,
  `+ - * / %`, comparisons, `&& || !`, and a set of built-in functions.
  A statement whose text does not parse, or that names an undeclared variable, does nothing that
  update, and the other statements still run. The game compiles each statement
  once, and a statement that fails gives no result. One vanilla statement assigns the undeclared
  `State`, so it never writes anything in the game either.
- `BSIsActiveModifier`: a slot writes true when the modifier activates and after each update, and
  false when it deactivates. An inverted slot writes the opposite.
- `BSModifyOnceModifier` runs one modifier when it activates and another when it deactivates, each
  for one update with no time. This can happen in a pass.
- `BSInterpValueModifier`, `hkbDampingModifier`, `BSSpeedSamplerModifier`,
  `BSDecomposeVectorModifier`, `BSGetTimeStepModifier`, `hkbTransformVectorModifier`,
  and `BSIStateManagerModifier`.

Bone modifiers work in model space: Havok's +Y forward, +X right, +Z up.

- `hkbTwistModifier` and `hkbRotateCharacterModifier`; the second turns the root motion.
- `BSLookAtModifier` turns the head bones, then the eye bones, towards the target, limited per
  bone and eased by the on and off gains. `BSDirectAtModifier` spreads a heading and pitch over
  its bone chain.

- `hkbFootIkModifier` moves each ankle by the difference between the probed ground and
  `m_originalGroundHeightMS`, with a two-bone solve from hip to ankle.
- `BSLimbIKModifier` bends a chain back from geometry the ground probe reports.
- `BSTweenerModifier` and `BSPassByTargetTriggerModifier` read world positions from the
  character context.
- `hkbKeyframeBonesModifier`, `hkbGetUpModifier`, and `hkbFootIkControlsModifier` only hand
  data to physics.
