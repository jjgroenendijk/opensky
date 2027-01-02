---
type: Game Behaviour
title: Behavior clips and blending
description: "How the game plays clips in a behaviour graph and blends poses: the clip window, triggers and annotations, synchronisation, blending, additive clips, the body-weight layer, and behaviour references."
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
  Mode 3 is ping-pong.

A graph finds a clip only through the character file's animation-name list. When the graph is
set up, each clip generator's animation name is cut to its file name, the text after the last
backslash, and put in lower case. It is matched against the list, keyed the same way. The folder
in the clip's own path is ignored, and when two list entries have the same file name, the last one
wins. The file loaded is the list entry's path, relative to the project folder, the folder that
holds the `behaviors` folder. The game resolves `.` and `..` in it.

An actor has no fallback. A clip whose file name is not in the list never gets an animation, and no
other folder is searched. An object that is not an actor loads such a clip from the path that the
clip itself names ([loading](clip-loading.md#a-clip-without-an-animation)). The first-person set
reuses the third-person names, such as `mt_idle.hkx`, under `_1stperson\animations\`. So a
first-person graph that searched the third-person folder would play third-person clips: the hands
hang at the hips, and the `Camera1st` track gets the third-person camera, 56.5 units behind the
head.

The list also names files outside the graph's own folder. The third-person list has 104 entries
that start with `..\`, and the first-person list has 165 entries under
`..\Animations\horse_rider\`, which are third-person files. The third-person list names no
`_1stperson` file. So `AOOven*` clips, which exist only in the third-person `byoh` folder, play
nothing in a first-person graph that names them. Two examples from the install:

- `..\SharedKillMoves\Human&SabreCat\Paired_1HMKillMove_SabreCatShortA.hkx` from
  `meshes\actors\character` is `meshes\actors\sharedkillmoves\...`, the paired kill moves.
- `..\Animations\horse_rider\Saddle_offset.hkx` from `meshes\actors\character\_1stperson` is
  `meshes\actors\character\animations\horse_rider\...`.

A clip with no animation, or whose file still loads, acts as an empty clip of 0.01333 s
([loading of animation clips](clip-loading.md)).

## Clip triggers and annotations

A clip tells the rest of the graph where it is with events. They come from two places.

`hkbClipTriggerArray` holds the authored triggers. A trigger fires when the update steps over it,
when its time is at or after the earlier time of the update and before the later time, the
half-open interval `[previous, current)`. So the start counts and the end does not. At a loop, a
turn, or the end of a play-once clip, the end counts too. Clip-done events are triggers, not a
separate mechanism.

An acyclic trigger (`m_acyclic`) is tested against a clock of its own. The clock adds each time step
times the playback speed. It does not go back to 0 at a loop, and nothing counts the cycles. So a
trigger inside the clip fires in the first cycle and not again. The clock also goes on after a
play-once clip has ended, so an acyclic trigger later than the clip's length can still fire.

The animation's own `hkaAnnotationTrack`s are the second source. They are not the same thing,
even though the `m_isAnnotation` flag suggests it. Skyrim's movement clip generators have an empty
`m_triggers`. `FootLeft` and `FootRight` are annotations inside `mt_walkforward.hkx` and its
siblings, at 0.2333 s and 0.8 s of a walk cycle
([byte layout](../formats/hka-animation.md#m_annotationtracks)). A runtime that reads only the
trigger array walks in silence ([footstep sounds](../audio/footstep-sounds.md)).

Both sources use the same crossing test. An annotation is a mark on the animation, not on the
generator, so:

- it is always cyclic: it comes round on every loop;
- its time is measured in the animation, so the window start is subtracted before the test;
- an annotation outside the window was cut away and never fires.

Inside a blend, every child with a weight above 0 raises its own triggers and annotations. A state
that a transition fades out is different: most often it raises none
([crossfades](behavior-state-machines.md#events-during-a-crossfade)). Two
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

Because the start counts, a mark on the first frame fires on the update that starts the clip.
Vanilla places such marks: `1HM_Equip.hkx` has `BeginWeaponDraw` at 0.0, and
[melee combat](../combat/melee.md) needs it to see a drawn weapon reach the hand. The same rule
holds for triggers and annotations.

A clip generator with flag 0x10 raises none of its animation's annotations, only its authored
triggers. 831 vanilla clips set it, and 816 of those have authored triggers: the author placed the
marks by hand. Without the flag nothing looks for doubles, so an annotation and an authored trigger
that name the same event raise it twice, unless both fall in the same update with the same payload.
A clip never raises an event that its graph marks as silent
(event flag 0x1).

A play-once clip with flag 0x1 keeps moving after its end. Each update gives the travel and the turn
of the clip's last piece, a piece as long as the update's time step. So the actor keeps the speed
and
the turn rate of the clip's end. The playback speed does not count here: a clip that played twice as
fast goes on at its normal speed. A clip that plays backwards uses its first piece. The update that
reaches the end stops at the end and adds nothing. The pose stays on the last frame, and no more
events fire. It lasts until the graph leaves the clip. Example: the last 1/30 s moves 10 units, so
the actor goes on at 300 units a second, 5 units in an update of 1/60 s. 21 vanilla clips set the
flag: dragon take-offs and perch launches, and the flee turns of four-legged animals.

`m_relativeToEndOfClip` applies to authored triggers only. It holds an offset from the end, not a
distance back from it, and vanilla writes it negative. Example: in `0_master.hkx`, the
`MT_JumpLand` clip places `JumpLandEnd` at `m_localTime` -0.8, meaning 0.8 s before the clip ends.
So the time is `window.length + m_localTime`. Subtracting put the trigger 0.8 s past the end, where
nothing crossed it. The root machine then entered `JumpLandState` on the first step off the ground
and never left, and every movement state below it was out of reach. A positive offset from the end
names a time outside the clip. It is refused, not folded back in, because firing it would fire an
event the author never placed.

### Clips that play backwards

A clip with a negative playback speed fires its triggers and annotations too. The interval is turned
round: the new time counts and the old time does not.

- At the wrap of a looping clip, first the marks from 0 to the old time fire, 0 included. Then the
  marks from the new time to the end fire, the end not included. So a mark exactly at the end does
  not fire at the wrap.
- A play-once clip starts at the end of its window, and counts its start offset from there. It stops
  at 0, and a mark at 0 fires.
- The acyclic clock runs back, so acyclic triggers never fire.

### Ping-pong clips

A ping-pong clip (mode 3) plays forward and then back.

- Events fire on the way back too.
- An event exactly at the end fires once at that turn. An event exactly at the start fires twice
  at that turn: once for the way in and once for the way out.
- A turn does not end a cycle for acyclic triggers. On the way back their clock runs backwards and
  fires nothing. On the next way forward it passes the same marks, so they fire again.
- The clip's travel also runs backwards on the way back. No loop step is added.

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

A clip's sync points come from the list of events the clip raises. Each time a clip starts, that
list holds first the clip's own triggers in file order, then the annotations of the animation file
in file order. With clip flag 0x10 the annotations stay out of the list, so they give no sync points
either. An annotation counts only when its name is an event of the graph, and its time minus the
crop at the start lies from 0 to the cropped length.

- The first 8 events of the list that the graph flags as sync points count. The list is not sorted
  by time, so with more than 8 the clip's own triggers win over annotations.
- The time of a sync point is the event time divided by the size of the playback speed. A trigger
  that counts from the end of the clip first gets the cropped length added. The time is kept between
  0 and the cropped length, except for an acyclic trigger, which keeps its own time.
- A clip with playback speed 0, or with no animation file, gives no sync points and no loop length.
- A ping-pong clip counts as twice as long, unless clip flag 0x2 is set. Its sync points are not
  repeated for the way back.

A synced blender keeps the sync points that all its active children share, in the
first child's order, and lines their phases up on them. With none shared, it matches only the
cycle rates: f = Σw / Σ(w / fᵢ), which is the weighted mean loop above. Additive children are
left out.

A `hkbBlendingTransitionEffect` with the sync bit set copies the old state's phase onto the new one
once, when the new clip starts. A new clip tied to the old state forever would never advance on its
own.

A clip forced onto another clip's phase reports no root motion for that update. It did not walk
there, so the difference between its samples is not travel.

`BSSynchronizedClipGenerator` plays its wrapped clip and takes part in phase sync like any clip,
because the wrapped generator is a plain `hkbClipGenerator`. A paired clip holds the tracks of
both characters. `m_SyncAnimPrefix` names the partner's half: the horse's mount clip reads the
tracks named `2_` plus a bone name, and the rider's graph reads the plain names. Each character
maps the tracks to its own bones by name ([riding](../world/riding.md)). Each half of a pair
enters its own state, with its own generator and prefix
([paired animations](paired-animations.md)). The graph reports the generator's
`m_fGetToMarkTime` and `m_bReorientSupportChar`, and each actor that does not lead moves to its mark
over that time ([paired animations](paired-animations.md#reaching-the-mark)). The mount clips have
a time of 0. `m_bApplyMotionFromRoot` says if the root track moves the actor or only its body
([synced movement](paired-animations.md#synced-movement)).

## Blending

A pose has one bone transform per skeleton bone. A clip gives only the bones it has tracks for. The
blend works bone by bone over the children that set the bone, and a bone no child sets ends in the
reference pose ([bones nobody sets](behavior-runtime.md#bones-nobody-sets)).

The blend adds children from left to right. After children of total weight W, the next child of
weight w enters at `w / (W + w)`. For two children of weights a and b that is exactly
`blend(first, second, weight: b / (a + b))`. For translation and scale the result is exactly the
weighted average.

- Translation and scale mix linearly.
- Rotation uses slerp on the shortest arc. So a turn from -10 to +10 degrees passes through 0, not
  180.
- A degenerate quaternion becomes the identity. Broken input must not produce a NaN pose.

Which children run, and how the reference pose fills in:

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

### Subtract last child

A blender can subtract its last child S from the others.

1. The other children are blended first, and normalised. This gives P.
2. The additive children are added to P.
3. S has the weight w: its own weight, held between 0 and 1, times its bone weight.
4. M is P mixed towards S by w. Position and scale mix linearly. Rotation is a normalised mix on
   the shortest way.
5. The result is P with M taken away:
   - rotation: P's rotation times the inverse of M's rotation;
   - position: P's position minus the new rotation applied to M's position;
   - scale: P's scale divided by M's scale, per axis.

The result is an additive pose, and adding it to M gives P again. With w = 1 it is the change from
S to P. With w = 0 it is no change. For example, with w = 1, a bone at position (0, 0, 10) in P and
(0, 0, 4) in S, both with no rotation, gives the change (0, 0, 6). The result has no root travel.
Float tracks also take part.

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

`weapAdj` is half of the actor's weight divided by 100, plus the [weapon
adjust](weapon-adjust.md) of the worn armour. Example with no such armour: weight 0 gives the full
skinny layer, weight 50 gives half of each, and weight 100 gives the full muscular layer.

Each clip holds no change at frame 0 and the full change from the middle frame on. All three
clips have hint 1. The skinny and muscular generators loop, but their crop windows keep only the
full change, so each plays as a constant. Example: `MT_Idle_Skinny` lasts 0.333 s, and its
`m_cropStartAmountLocalTime` of 0.2 s skips the frames before the full change.

## Behavior references

`0_master.hkx` is a shell. Its jump, movement, combat, and magic branches are
`hkbBehaviorReferenceGenerator` nodes. Each names another behavior file, such as `mt_behavior.hkx`
or `1hm_behavior.hkx`, one of the 18 files beside it. Every movement state the player has is behind
one of them.

In the game, one name table joins them. When a character's behavior project first loads, the event,
variable, and character property names of the root file and of every file it references are
merged into one table per project. A get or a set of a variable by name, and an event sent by name,
go through that table. So a name only a referenced file declares still reaches it. Examples from
the vanilla files: `pa_KillMoveShieldBashSlash` and `IsAttackReady` are declared in
`1hm_behavior.hkx` and not in `0_master.hkx`. `IsEquipping` is written by the `isActive` of
`WeapEquipRoot` in `weapequip.hkx`.
The game builds one list of active nodes per frame. A shared node is in it once. One pass gives
each node one time step, copied from one parent, never added up over parents. A child of a synced
blend gets the step rescaled to the shared cycle, and a node that does not advance gets 0. Then each
node updates once, and every parent reads the same result. So a shared clip plays at 1x and fires
its marks once.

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
