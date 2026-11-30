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

The landing path does not end at the landing point. The path builder looks at the idles
`ActionFlyStop` would pick and takes each clip's root travel from the motion data in
`animationdatasinglefile.txt`, not from the clip's root track: its offset, its turn, its length,
and its flat speed (flat distance divided by length). The landing heading is the perch's
heading, or without a perch the flat direction from the start to the goal. The approach point is
the landing point minus the clip's travel, turned into the landing heading. The first clip whose
way from the approach point is clear is kept. The path is built to the approach point.

The approach clips have these end travels (right, forward, up); every touchdown clip has none:

| Clip | Travel | Length |
| --- | --- | --- |
| `CLIP_Land_Default_Vertical_Approach`, and its Left90, Right90, Left180, Right180 | (0, 0, −2,048) | 3.33 s |
| `CLIP_Land_Injured_Vertical_Approach`, and its turns | (0, 0, −2,048) | 1.33 s |
| `CLIP_Land_Default_Approach` | (0, 2,048, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Left90` | (−2,048, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Right90` | (2,048, 0, −2,048) | 3.33 s |
| `CLIP_Land_Default_Approach_Left180`, `_Right180` | (0, −2,048, −2,048) | 4.33 s |
| `CLIP_Land_Perch_TowerAttack` | (0, 2,048, −2,048) | 1.33 s |

The tower touchdown clips `CLIP_Land_Perch_Tower_Touchdown` and
`CLIP_Land_Perch_Tower_Vertical_Touchdown` both play `MTLandVertical_Tower.HKX` (1.333 s) with no
travel. The tower landing's approach state has no clip of its own, and
`BSTweenerModifier_Land_Perch` reads `TweenPosition` and `TweenRotation`. So a vertical approach
puts the approach point 2,048 units straight above the perch. Example: for the Helgen tower perch
at (16643, -81299, 9143), the approach point is (16643, -81299, 11191).

For a perch, the goal is the furniture reference's own position and its rotation about the
vertical axis. A ground landing with a search radius first looks for a clear spot.

When the path is flown, the engine sets phase 4, runs `ActionFlyStop`, and sets the tween target:

| Variable | Value |
| --- | --- |
| `TweenPosition` | The landing point: the perch position |
| `TweenRotation` | The landing heading |
| `TweenEntryDirection` | The landing heading minus the dragon's heading, wrapped to 0 to 2π, divided by 2π |
| `TweenSpeed` | The flat speed of the chosen clip, written when the landing path is built |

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

So the path ends at the approach point of a vertical approach clip, 2,048 units above the perch.
The 60 flat units are not in the clip. `HasTweenSpeed` read false through the whole flight.
