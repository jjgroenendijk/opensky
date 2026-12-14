---
type: Subsystem
title: Behavior clips and blending
description: How a behavior graph plays a clip, fires triggers and animation annotations, keeps
  clips in phase, blends poses per bone, and runs another behavior file through a reference.
tags: [engine, animation, havok, hkx, behavior]
---

# Behavior clips and blending

This page covers the pose side of the [behavior graph runtime](behavior-runtime.md): clips,
their events, and how poses mix. The clip data itself is on the
[hka animation](../formats/hka-animation.md) page.

## Clips

The clip window is the part of the animation a generator plays: `m_cropStartAmountLocalTime` is
cut from the front and `m_cropEndAmountLocalTime` from the back. Every time below is measured inside
that window.

- Local time advances by `deltaTime * m_playbackSpeed`. When `m_enforcedDuration` is positive, it
  is also multiplied by `window / m_enforcedDuration`.
- `m_startTime` places a clip that just became active. A bound value wins over the authored one,
  as for every bound member. The sword swings in `1hm_behavior.hkx` author 0.333 s but bind
  `attackIntroLength`, which starts at 0. Played from 0.333 s, a swing skips its `preHitFrame` and
  `weaponSwing` triggers, and `weaponSwing` opens the window in which `attackStart` chains the next
  swing.
- `m_mode` 0 stops at the window end. Mode 1 loops. Mode 2 reads `m_userControlledTimeFraction`.
  Mode 3, ping-pong, runs as a loop and is counted.
- Sampling goes through the spline animation decoder, behind a clip interface, so the runtime does
  not care who loads the bytes.

A graph finds a clip only through the character file's animation-name list. When the graph is
set up, each clip generator's animation name is cut to its file name, the text after the last
backslash, and put in lower case. It is matched against the list, keyed the same way. The folder
in the clip's own path is ignored, and when two list entries have the same file name, the last one
wins. The file loaded is the list entry's path, relative to the project folder, the folder that
holds the `behaviors` folder. The engine resolves `.` and `..` in it.

There is no fallback. A clip whose file name is not in the list never gets an animation, and no
other folder is searched. The first-person set reuses the third-person names, such as
`mt_idle.hkx`, under `_1stperson\animations\`. So a first-person graph that searched the
third-person folder would play third-person clips: the hands hang at the hips, and the `Camera1st`
track gets the third-person camera, 56.5 units behind the head.

The list also names files outside the graph's own folder. The third-person list has 104 entries
that start with `..\`, and the first-person list has 165 entries under
`..\Animations\horse_rider\`, which are third-person files. The third-person list names no
`_1stperson` file. So `AOOven*` clips, which exist only in the third-person `byoh` folder, play
nothing in a first-person graph that names them. Two examples from the install:

- `..\SharedKillMoves\Human&SabreCat\Paired_1HMKillMove_SabreCatShortA.hkx` from
  `meshes\actors\character` is `meshes\actors\sharedkillmoves\...`, the paired kill moves.
- `..\Animations\horse_rider\Saddle_offset.hkx` from `meshes\actors\character\_1stperson` is
  `meshes\actors\character\animations\horse_rider\...`.

Clips load lazily. Nothing loads with the project. A clip loads when its generator becomes active,
with a use count per list entry, and the clip activates again once the load is done; a pending
load is checked on every update. A file that is in no archive and not loose marks the clip
unavailable, and it is not tried again. On deactivation, a pending load is cancelled and a loaded
clip is released.

A clip with no animation is 0.01333 s long. A play-once clip reaches its end on its first update,
so its end-relative triggers fire at once; a looping one stays at time 0. Its authored triggers
stay, but it has no annotations. It writes no bone transforms, yet it still takes its full pose
weight.

## Clip triggers and annotations

A clip tells the rest of the graph where it is with events. They come from two places.

`hkbClipTriggerArray` holds the authored triggers. A trigger fires when the update steps over it,
on the half-open interval `(previous, current]`. `m_acyclic` fires on the first cycle only.
Clip-done events are triggers, not a separate mechanism.

The animation's own `hkaAnnotationTrack`s are the second source. They are not the same thing,
even though the `m_isAnnotation` flag suggests it. Skyrim's movement clip generators have an empty
`m_triggers`. `FootLeft` and `FootRight` are annotations inside `mt_walkforward.hkx` and its
siblings, at 0.2333 s and 0.8 s of a walk cycle
([byte layout](../formats/hka-animation.md#m_annotationtracks)). A runtime that reads only the
trigger array walks in silence ([footstep sounds](footstep-sounds.md)).

Both sources use the same crossing test. An annotation is a mark on the animation, not on the
generator, so:

- it is always cyclic: it comes round on every loop;
- its time is measured in the animation, so the window start is subtracted before the test;
- an annotation outside the window was cut away and never fires.

Inside a blend, every child with a weight above 0 raises its own triggers and annotations. Two
blended walk clips that both mark `FootLeft` raise it twice in one cycle, a few frames apart. A
clip that starts fresh begins at its authored start; only a child that joins a running
synchronised blend takes the blend's phase. So a walk that stops and starts again often plays its
first foot mark each time.

A graph that declares no event by the annotation's name does not react to it. This is not an error:
one animation is played by behavior files that care about different marks. The listeners hear an
annotation only when the graph's project declares its whole text, or the part before its first dot,
such as `SoundPlay` for `SoundPlay.<editor ID>` ([animation events](animation-events.md#sources)).
Any other annotation is dropped. A child graph's event that its parent does not declare reaches the
listeners by the same test.

One exception to the half-open interval applies to annotations only. The update that starts a clip
covers the closed interval from its start time. Vanilla places marks on the first frame and means
them: `1HM_Equip.hkx` has `BeginWeaponDraw` at 0.0. Under the half-open rule such a mark could never
fire, and [melee combat](melee-combat.md) could not see a drawn weapon reach the hand. Later
updates stay half-open, so a mark is never fired twice.

`m_relativeToEndOfClip` applies to authored triggers only. It holds an offset from the end, not a
distance back from it, and vanilla writes it negative. Example: in `0_master.hkx`, the
`MT_JumpLand` clip places `JumpLandEnd` at `m_localTime` -0.8, meaning 0.8 s before the clip ends.
So the time is `window.length + m_localTime`. Subtracting put the trigger 0.8 s past the end, where
nothing crossed it. The root machine then entered `JumpLandState` on the first step off the ground
and never left, and every movement state below it was out of reach. A positive offset from the end
names a time outside the clip. It is refused, not folded back in, because firing it would fire an
event the author never placed.

## Clip synchronization

Two mechanisms keep clips in phase. Clip evaluation reads the phase after it advances local time.

A `hkbBlenderGenerator` with the sync flag (0x1), or whose `m_indexOfSyncMasterChild` names a
child, plays its children on one shared cycle. Phase is local time as a fraction of the clip's
window. The shared cycle is the master's loop, or else the weight-averaged loop of the playing
children. Each child plays at its own loop over the shared one, so all loops end together.
Example: loops of 1 s and 2 s at equal weight share 1.5 s; after 0.3 s the short clip is at 0.2 s
and the long one at 0.4 s, both at phase 0.2. Without this, a walk clip and a run clip of
different lengths drift apart, and their legs pull against each other.

The leader (the master, or the heaviest child) runs first. Its phase is then copied onto the
others when they are more than 0.2% of a loop away, which happens when a child starts playing.
Each result goes back at its own index, so the blend still adds up in declared order. Only the
leader raises its clips' annotations. The vanilla speed blenders play one clip file at several
speeds, so every follower would repeat the leader's `FootLeft` and `FootRight`.

A `hkbBlendingTransitionEffect` with the sync bit set copies the old state's phase onto the new one
once, when the new clip starts. A new clip tied to the old state forever would never advance on its
own.

A clip forced onto another clip's phase reports no root motion for that update. It did not walk
there, so the difference between its samples is not travel.

`BSSynchronizedClipGenerator` plays its wrapped clip and takes part in phase sync like any clip,
because the wrapped generator is a plain `hkbClipGenerator`. A paired clip holds the tracks of
both characters. `m_SyncAnimPrefix` names the partner's half: the horse's mount clip reads the
tracks named `2_` plus a bone name, and the rider's graph reads the plain names. Each character
maps the tracks to its own bones by name ([riding](riding.md)). Each half of a pair
enters its own state, with its own generator and prefix
([paired animations](paired-animations.md)). The graph reports the generator's
`m_fGetToMarkTime` and `m_bReorientSupportChar`, and the paired idle moves the partner to the
mark over that time ([paired animations](paired-animations.md#reaching-the-mark)). A
mount does not use them: the player is linked to the mount's root for the whole clip.

## Blending

A pose has one bone transform per skeleton bone, starting from the reference pose. A clip gives only
the bones it animates. The full pose is what blending needs: two children that animate different
bones must still mix bone by bone, and a bone neither animates must come out as the reference pose.
The skeleton pose code composes the same way, so both agree on what a bone without animation is.

The blend adds children from left to right. After children of total weight W, the next child of
weight w enters at `w / (W + w)`. For two children of weights a and b that is exactly
`blend(first, second, weight: b / (a + b))`. For translation and scale the result is exactly the
weighted average.

- Translation and scale mix linearly.
- Rotation uses slerp on the shortest arc. So a turn from -10 to +10 degrees passes through 0, not
  180.
- A degenerate quaternion becomes the identity. Broken input must not produce a NaN pose.

Which children run, and how the reference pose fills in, follows a clean-room read of the game
that returned behaviour only:

- A non-parametric weight is clamped to 0 to 1.
- With the smooth-generator-weights flag (0x4) each weight becomes `3w^2 - 2w^3` on every update.
  There is no smoothing over time.
- A child runs when its weight is not 0, when it is the sync master, or always with flag 0x8.
- A bone whose weights sum to s, below `m_referencePoseWeightThreshold` T, takes the reference pose
  at weight `T - s`, normalised over T. A bone no child reaches is the reference pose.

The pose blend uses `m_weight`. Root travel uses `m_worldFromModelWeight`, which exists so a child
can drive motion without driving the pose.

### Parametric blend

With the parametric flag (0x10), a child's `m_weight` is not its share but its place along
`m_blendParameter`. In `mt_behavior.hkx` the speed blenders, such as `MT_ForwardBlend`, bind
it to `SpeedSampled` and place walk at 82 and run at 351. The direction blender
`MT_Direction_Blend` leaves it unbound: the `BSCyclicBlendTransitionGenerator` around it binds
`fBlendParameter` to `Direction` and hands that value down. Only the two children around the
parameter play, with linear shares. Example: walk at 0, run at 100, and sprint at 300 with a
speed of 50 give half walk and half run, and the sprint
clip does not play. Below the first place or above the last, that child plays alone. With the
cyclic flag (0x20), the axis wraps from `m_maxCyclicBlendParameter` back to
`m_minCyclicBlendParameter`, so a direction of 315 between children at 270 and 0 (360) is half
each. The root travel weight `m_worldFromModelWeight` is scaled by the same share.

The flag values come from the class reflection data of `hkbBlenderGenerator`
([hkxcmd](https://github.com/figment/hkxcmd/blob/master/compat/hkbBlenderGenerator_1.cpp)). Its
runtime members `m_sortedChildren`, `m_beginIntervalIndex`, `m_endIntervalIndex`, and
`m_endIntervalWeight` show the two-child interval. The exact maths is not documented.

A child's `m_boneWeights` (`hkbBoneWeightArray`) scales its weight per bone. An upper-body layer
needs this. Skyrim's player graph blends a full-body movement pose with a left-arm pose and a
right-arm pose, and each arm child masks itself to its own arm. Without the mask, three unrelated
poses would be averaged over the whole skeleton. A mask shorter than the skeleton counts at full
weight past its end, not zero. Short masks are normal in mod data, and reading the rest as zero
would drop every bone the author did not reach.

### Additive clips

An additive clip stores a change per bone, not a pose. Its binding's `m_blendHint` is 1
([hkaAnimationBinding](../formats/hka-animation.md#binding-layout-72-bytes)). The vanilla
character graph uses them for body weight: `BodyWeightBlend` mixes `mt_idle.hkx` with the additive
`mt_idle_skinny.hkx` and `mt_idlemuscularoffset.hkx`. Their tracks hold small turns and identity
rotations, so played as a pose they lift the arms into a T-pose.

- A clip generator over an additive clip gives an additive pose: its samples land on bones with
  no change, not on the reference pose.
- A blender first blends its full children as above. Then it adds each additive child on top, at
  that child's own weight, scaled by its bone mask. Additive weights are not normalised.
- A blender with only additive children gives an additive pose.
- To add change D to base B at weight w, the full result R applies D in the parent's frame:
  `R.t = D.t + D.q * B.t`, `R.q = D.q * B.q`, `R.s = D.s * B.s`. Then the bone mixes B and R by w:
  linear for translation and scale, and a normalised lerp of the sign-aligned rotations.
- The game's Havok has only two hint values. A hint other than 1 plays as a normal clip.
- Every other place that mixes or edits poses (a transition, a crossfade, a bone switch, a
  modifier, the graph's output) first adds an additive pose to the reference pose.

The order, the weighting, and the hint values come from a clean-room read of the game. A
blender's subtract-last-child mode is not decoded.

### Body-weight layer

`BodyWeightBlend` in `mt_behavior.hkx` has the idle behaviour at weight 1 and three additive
clips. Two of the clip weights are bound to variables:

| Child | Clip | Weight | What it changes at full weight |
| --- | --- | --- | --- |
| 1 | `MT_IdleMuscularOffset.hkx` | `bodyMorphMuscular` | Pushes the arms out, about 2 units at the hand |
| 2 | `MT_Idle_Skinny.hkx` | `bodyMorphWeight` | Draws the arms in, 3 to 5 units at the hand |
| 3 | `FemaleBodyMorph.hkx` | 0, not bound | Never plays |

The graph sets both variables itself. `BodyMorphWeightExpressionModifier` in the same file
evaluates:

```text
bodyMorphWeight = clamp((1 - 2*weapAdj), 0 , 1)
bodyMorphMuscular = clamp((2*weapAdj), 0 , 1)
```

The engine writes `weapAdj`: the actor's weight divided by 100. The range 0 to 1 is OpenSky's
reading of the expression, which crosses over at 0.5, the default weight of 50. No source states
it. Example: weight 0 gives the full skinny layer; weight 50 and above give the full muscular
layer. `openskycli game state actors` shows all three values under `graph.bodyWeight`.

Each clip holds no change at frame 0 and the full change from the middle frame on. All three
clips have hint 1. The skinny and muscular generators loop, but their crop windows keep only the
full change, so each plays as a constant. Example: `MT_Idle_Skinny` lasts 0.333 s, and its
`m_cropStartAmountLocalTime` of 0.2 s skips the frames before the full change.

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

`0_master.hkx` is a shell. Its jump, movement, combat, and magic branches are
`hkbBehaviorReferenceGenerator` nodes. Each names another behavior file, such as `mt_behavior.hkx`
or `1hm_behavior.hkx`, one of the 18 files beside it. Every movement state the player has is behind
one of them.

A reference is resolved by name. The engine reads the file from the archives. A test uses a table
built in code. The referenced file becomes its own instance over its own decode, with the parent's
skeleton and clip source. It has its own variables, events, and node state, like Havok's
`hkbBehaviorGraph`.

In the game, one name table joins them. When a character's behavior project first loads, the event,
variable, and character property names of the root file and of every file it references are
merged into one table per project. A get or a set of a variable by name, and an event sent by name,
go through that table. So a name only a referenced file declares still reaches it. Examples from
the vanilla files: `pa_KillMoveShieldBashSlash` and `IsAttackReady` are declared in
`1hm_behavior.hkx` and not in `0_master.hkx`. `IsEquipping` is written by the `isActive` of
`WeapEquipRoot` in `weapequip.hkx`.

The two instances are joined only by names:

- Variables pass from parent to child before every child update, for every name both declare. A
  name only the child declares keeps its own value: that is the sub-behavior's private state.
- Each variable the child writes in its update, or as its reference stops, passes back up to the
  parent when the parent declares it. So `IsEquipping`, written in `weapequip.hkx`, reaches the
  engine.
- A read by name the parent does not declare is answered by the first running child that does,
  such as `bIsSynced` or `IsAttackReady`. An event the parent does not declare is queued when a
  referenced file declares it, and passes down by name. The file counts whether its graph has run
  yet or not: `crossbowAttackStart` is declared only in `1hm_behavior.hkx`, and it is a known
  event before the player first draws a weapon.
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

The game builds one list of active nodes per frame. A shared node is in it once. One pass gives
each node one time step, copied from one parent, never added up over parents. A child of a synced
blend gets the step rescaled to the shared cycle, and a node that does not advance gets 0. Then each
node updates once, and every parent reads the same result. So a shared clip plays at 1x and fires
its marks once (clean-room read of `SkyrimSE.exe` 1.7.104.0, 2026-11-16, behaviour only).

```mermaid
flowchart TD
    Body[Body layer] --> M[Locomotion machine<br/>shared node]
    Left[CarryLeftArmBehavior] --> M
    Right[CarryRightArmBehavior] --> M
    M --> W[MT_ForwardBlend: walk clips]
    W -. "one time step per frame" .-> U[Update once]
    U -. "FootLeft, FootRight once" .-> E[Events]
    U --> R[Pose read by all three parents]
```

The event rule matters. The active set already holds everything the parent pushed in on the previous
update. Raising it back made every crossing event bounce between the graphs forever. The vanilla
player graph re-fired `moveStart` and `IdleStop` on all 120 steps of a walked second, which filled
the bounded event queue and pushed the real footstep tags out.

Lookup uses the file name alone, ignoring case, in the folder the root file came from. So the
first-person set under `meshes\actors\character\_1stperson\behaviors\` and the third-person set
stay apart without either being named. A name no source can supply counts one
`unresolvedBehaviorReference`.
