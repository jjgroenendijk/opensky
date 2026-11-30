---
type: Engine
title: Dragon landing and take-off
description: How a flying dragon's landing path, approach clip, and tween bring it onto a perch or
  the ground, and how it takes off, with Alduin's Helgen landing as observed.
tags: [engine, actors, animation, ai]
---

# Dragon landing and take-off

A flying dragon lands and takes off through clips and a tweener in its behaviour graph. The
engine builds the path and writes the tween target ([dragon flight](dragon-flight.md)).

## Landing

The landing path does not end at the landing point. It ends at the approach point, where the
landing clip starts. The path builder picks the clip once, when it builds the path, and keeps
the chosen idle and its flat speed with the landing; a save keeps both.

```mermaid
flowchart TD
    A[Collect the ActionFlyStop idles whose conditions pass] --> B{Any?}
    B -- no --> R[The landing is refused]
    B -- yes --> C[Next candidate]
    C --> D{Is it the last one?}
    D -- yes --> K[Keep it, untested]
    D -- no --> E[Approach point from the clip's travel]
    E --> F{Every test point clears the maximum heights?}
    F -- yes --> K
    F -- no --> C
```

### Candidates

The builder walks the idle tree under `ActionFlyStop` depth first: a node, then its children in
sibling order. A node whose conditions fail is skipped with everything below it. Every passing
node with an animation event joins the list; a node without one, such as `FlyStopPerchRoot`, only
gates its children. This differs from an ambient idle, where the first passing child wins
([idle runtime](idle-runtime.md#selection)). The dragon is the subject; the Target is the perch
it heads for.

For each candidate the builder predicts which clips the graph plays when the idle's event is
raised from the current state. It follows blenders with their current weights, so
`TweenEntryDirection` picks the approach clip. The candidate's travel is the weighted sum of
those clips' root travel from the motion data in `animationdatasinglefile.txt` (a mirrored clip
has its right part negated), times the actor's scale. Its length is the longest clip divided by
its playback speed, and its flat speed is the flat travel divided by the length, or 0 for a
length of 0.

The landing heading is the perch's heading, or without a perch the flat direction from the
start to the goal. The approach point is the landing point minus the travel, with its right and
forward parts turned into the landing heading; the up part is unchanged.

### Clearance test

The test casts nothing and ignores collision, actors, and the perch furniture. It compares
heights against the stored maximum heights of the worldspace.

The radius `r` is the race's flight radius times the actor's scale while the dragon flies
(`GetFlyingState` 1 to 4). Otherwise it is half the X extent of the actor's bounds times its
scale, at least 16.

For each candidate but the last:

1. The direction `d` is the normalised travel, from the approach point toward the landing point.
2. The cut-back distance is `r`, or `2r / |d.z|` when `|d.z|` is above 0.0001: `2r` for a
   vertical clip, about `2.83r` for a 45 degree clip.
3. The end point is the landing point moved back along `d` by the cut-back distance, so the last
   stretch near the landing point is never tested.
4. The end point is tested first. Then the points from the approach point toward the end point,
   every `r` units: `k = 0` to `floor(length / r)`.

A point passes when its height is at least the highest stored maximum height in a square around
it, plus `r`. The square's half size is `r` rounded up to a multiple of 128, sampled every 128
units. In a loaded cell the height comes from the cell's `MHDT` grid
([world records](../formats/world-records.md#how-the-game-uses-the-cell-extras)); elsewhere it
comes from the worldspace's coarse grid. In an interior every point passes.

When no candidate passes, the last one is kept without a test. The landing is refused only when
no idle passes its conditions, or when a ground search finds no spot.

A dragon in low or middle-low processing builds no such path. It takes a candidate with no
travel, or else the last one, and keeps the perch itself as the goal.

### Approach clips

The approach clips have these end travels (right, forward, up); every touchdown clip has none:

| Clip | Travel | Length |
| --- | --- | --- |
| `CLIP_Land_Default_Vertical_Approach`, and its Left90, Right90, Left180, Right180 | (0, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach` | (0, 2,048, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Left90` | (−2,048, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Right90` | (2,048, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Left180`, `_Right180` | (0, −2,048, −2,048) | 4.33 s |
| `CLIP_Land_Injured_Approach` | (0, 2,048, −2,048) | 1.33 s |
| `CLIP_Land_Injured_Approach` Right90, Left90 | (±2,048, 0, −2,048) | 1.33 s |
| `CLIP_Land_Injured_Approach` Right180, Left180 | (0, −2,048, −2,048) | 1.83 s |
| `CLIP_Land_Injured_Vertical_Approach`, and its turns | (0, 0, −2,048) | 1.33 s |
| `CLIP_Land_Hasty_Approach` | (0, 2,048, −2,048) | 1.33 s |
| `CLIP_Land_Hasty_Approach` Right90, Left90 | (±2,048, 0, −2,048) | 1.83 s |
| `CLIP_Land_Hasty_Approach` Right180, Left180 | (0, −2,048, −2,048) | 2.33 s |
| `CLIP_Land_Hasty_Vertical_Approach`, and its turns | (0, 0, −2,048) | 1.33 s |
| `CLIP_Land_Perch_TowerAttack` | (0, 2,048, −2,048) | 1.33 s |

The tower landing states reuse the injured approach blenders: `ST_Land_Perch_Tower_Approach`
plays `BLD_Land_Injured_Approach`, and `ST_Land_Perch_Tower_Vertical_Approach` plays
`BLD_Land_Injured_Vertical_Approach`. That is why `FlightCrashLandLoadEffect` fires on
`FlyStopPerchTower`. Their touchdown clips `CLIP_Land_Perch_Tower_Touchdown` and
`CLIP_Land_Perch_Tower_Vertical_Touchdown` both play `MTLandVertical_Tower.HKX` (1.333 s) with
no travel, and `BSTweenerModifier_Land_Perch` reads `TweenPosition` and `TweenRotation`.

For a perch, the goal is the furniture reference's own position and its rotation about the
vertical axis. A ground landing with a search radius first looks for a clear spot; when it
finds none, the landing is refused. The landing point, later `TweenPosition`, is kept before the
goal becomes the approach point.

When the path is flown, the engine sets phase 4, runs `ActionFlyStop`, and sets the tween target:

| Variable | Value |
| --- | --- |
| `TweenPosition` | The landing point: the perch position |
| `TweenRotation` | The landing heading |
| `TweenEntryDirection` | The landing heading minus the dragon's heading, wrapped to 0 to 2π, divided by 2π |
| `TweenSpeed` | The stored flat speed of the chosen clip |

Each `BLD_Land_*_Approach` blender, and both `BLD_Hover_Enter_*` blenders, blend their straight,
right 90, right 180, left 180, and left 90 clips by `TweenEntryDirection`. The clip's root motion
and the graph's tweener (`BSTweenerModifier_Land_Perch`, `BSTweenerModifier_Tweening`) then carry
the dragon to `TweenPosition` and `TweenRotation`. For a grab, `BSTweenerModifier_FlightGrab` does
the same while `bAllowFlightKillGrabTween` is set; while `bTweenUpdate` is true on a grab path,
the engine writes `TweenPosition` to the grabbed actor's position each frame, and `TweenRotation`
to the heading toward it when it is more than 0.1 units away. On
`FlightCrashLandStart` during a landing the engine puts the dragon on the landing point with the
landing heading at once.

`fAIMarkerDestinationRadius` is 25 in the program and 50 in `Skyrim.esm`, so 50 applies. Within
it of its perch, a dragon that can fly goes straight to phase 5. A dragon that cannot fly walks.
The graph slows down from `DistToGoal` and `TweenSpeed`: it goes to the feather stop when the
tween speed is below 5, the goal is within 2,048 units, and the speed is above 500.

## Take-off

A take-off path has no length: it starts and ends where the dragon is. Its builder picks the
clip from the `ActionFlyStart` idles, or the `ActionHoverStop` idles for a hovering dragon, with
the same clearance test along the clip's travel. Then the engine runs the action and sets the
tween target to the dragon's own position and heading. The clip's root motion moves the dragon,
and the first curve starts when the next path does. A take-off from a perch works the same way.

## Alduin's landing at Helgen, as observed

The reference game, sampled every frame while `MQ101` brings Alduin (`00032DB7`) to the tower
perch at (16643, -81299, 9143), heading 4.72 radians:

| Stretch | What was seen |
| --- | --- |
| Start | Enabled in the air, 3,800 units above the ground. `TargetSpeed` 7,400; the speed grows from 900 to 2,000 in about 2 s on a fixed heading |
| Path | `TargetSpeed` 2,000. The heading turns at up to about 0.8 radians per second, then holds. The dragon flies one straight slanted line, `MoveDirZ` -0.4, at 1,730 to 2,000 units per second. `DistToGoal` counts down from 7,060 |
| End of path | 2,050 units above the perch and 60 units to its side, with `DistToGoal` 2.6 |
| After the fly stop | Straight down onto the perch at the same 1,730 units per second, 1.3 s. The heading turns evenly from 4.78 to 4.72, about 0.007 radians a frame. `Pitch` rises from 71 to 89 |
| On the perch | The position holds. `Speed` reads 0 after 1.3 s more. `IsOnGround` stays false |
| Later | A second landing path writes `TweenSpeed` 1,534; the first wrote 0, as its clip has no flat travel |

The vertical drop is the last candidate taken untested. `MQ101Alduin` is in
`DragonAlwaysCombatLandsList`, so its candidates are `FlyStopPerchTowerDefault`,
`FlyStopPerchTowerVertical`, `FlyStopHastyAlwaysDefault`, and `FlystopHastyAlwaysVertical`. The
`MHDT` squares next to the perch hold the tower roof at 9,728, while the ground around is about
8,200 to 8,350. With Alduin's flight radius of 400:

- `FlyStopPerchTowerDefault`, straight approach: the end point is 800 back and 800 up, at z
  9,943, below 9,728 + 400. It fails.
- `FlyStopPerchTowerVertical`: the end point is 800 straight above the perch, at z 9,943. It
  fails the same way.
- `FlyStopHastyAlwaysDefault`, straight approach: it fails like the tower default.
- `FlystopHastyAlwaysVertical` is the last one, kept untested: 2,048 straight above the perch,
  flat speed 0, 1.333 s.

The 60 flat units at the end of the path are not in the clip. The second landing's `TweenSpeed`
of 1,534 matches a 45 degree injured or hasty approach (2,048 over 1.333 s is 1,536).
`HasTweenSpeed` read false through the whole flight.
