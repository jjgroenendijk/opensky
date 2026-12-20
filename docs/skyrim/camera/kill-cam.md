---
type: Game Behaviour
title: Kill cam, cinematic camera, and camera shake
description: When a kill cam plays, how a chosen camera shot moves the eye and slows the world, and how
  script camera shakes work.
tags: [engine, camera, combat]
---

# Kill cam, cinematic camera, and camera shake

A kill cam is a short scripted camera sequence after a killing blow. The game picks it from
the `CPTH` camera path tree and plays the `CAMS` shots of the chosen path. The records and the
walk that picks the shots are on the [camera records](../formats/camera-records.md#shot-selection)
page.

## When it plays

A kill cam plays when all of these are true:

- The player made the kill.
- The dead actor was hostile to the player.
- No other hostile actor in combat is left. Vanilla shows kill cams only on the last enemy.
- A roll against `fKillCamBaseOdds` times the player's own chance passes. The install sets
  `fKillCamBaseOdds` to 1.

A player [kill move](../animation/paired-animations.md#kill-moves) starts its kill cam at once and
skips the odds and the last-enemy rule. The kill-move idle already tested the last enemy. The
death at the end of the kill move starts no second kill cam.

## Bow and spell kill cams in the game

The game decides a ranged kill cam at the release: when the bow, crossbow, or staff looses, or the
spell leaves the hand. This is before the projectile lands. A melee kill uses kill moves instead.

```mermaid
flowchart TD
    R[Release] --> A{Kill cams on, none running?}
    A -- no --> N[No kill cam]
    A -- yes --> B{At most one enemy in combat?}
    B -- no --> N
    B -- yes --> T{Aim target alive, and the hit will kill?}
    T -- no --> N
    T -- yes --> D{Bow drawn to at least 0.8? Crossbows skip this}
    D -- no --> N
    D -- yes --> L{Clear line from the player to the target?}
    L -- no --> N
    L -- yes --> C{Chance check passes?}
    C -- no --> N
    C -- yes --> K[Kill cam follows the projectile]
```

The target is the aim help target ([projectiles](../combat/projectiles.md#aim-help-in-the-game)), or
when there is none, the result of a wider search around the aim.

The chance check passes at once when the target is 2500 units or more away, when its level is
higher than the player's, or when the player's health is below 5 percent. Otherwise:

```text
chance % = max(distance / 25, 50) - bonus
```

The bonus is 20 for a sneak kill with a bow or crossbow while undetected, 0 for a target that is a
hostile threat, and 10 for any other target. It goes up by 10 more when the target's level is below
0.3 times the player's. Example: a target 1500 units away that is no threat gives
`max(60, 50) - 10 = 50` percent.

During the shot:

- The `CAMS` location and target can be the projectile. `ArrowCloseUp` in `Skyrim.esm` flies with
  the projectile, with a global time of 0.33, a max time of 5 s, and a min time of 0.05 s.
- A shot's player and target time multipliers of 0 or less fall back to 6 for the player and 1 for
  the target.
- The kill cam runs for the sum of its shots' max times, or 20 s when that is about 0
  ([shot selection](../formats/camera-records.md#shot-selection)). A ranged one also ends at
  6 seconds while the target is not dead yet.
- The projectile turns toward the target by up to 15 degrees, aimed to make up for gravity.
- From its second frame of flight, the projectile is marked once it comes within a shot's near
  target distance of the target. A shot with a near target distance then ends
  ([CAMS](../formats/camera-records.md#cams)).
- The camera stops following the projectile when its impact is resolved. The shot goes on,
  framed on the target.

## Playing a shot

A shot plays in stages, one per `CAMS` action group (shoot, fly, hit, zoom).

- The eye follows the `NiCamera` in the shot's mesh. The mesh is authored around the
  anchor actor (`CAMS` location) in the actor's own frame, so the track is turned by the
  actor's heading and added to the actor's position. The track layout is on the
  [NIF](../formats/nif.md#camera-animation) page.
- With `CAMS` flag 0x02, or with no track, the camera looks at the chest of the shot's target
  actor, or at the target-percent point between the actors when that is above 0. The shot then
  ends early when the eye comes within 25 units of that point. Otherwise the camera looks down
  the track's own +X axis, the Gamebryo camera forward axis.
- A stage lasts as long as its track: stop time minus start time. `CAMS` max time caps it,
  and min time is a floor. A shot with no track and no max time lasts 1.5 seconds. A shot whose
  min and max times are both 0 rules its path out: `ExitPlaybackCamHolder`, the only shot of every
  `Exit` path, is such a shot, so a walk that ends on an `Exit` path plays no kill cam.
- At a shot change the camera glides or cuts as the path's zoom byte says
  ([the zoom byte](../formats/camera-records.md#the-zoom-byte)). While it glides, the world runs
  at 0.0001. The game draws no radial blur during a glide
- The camera runs at real time while the world runs slower. The world scale is the global
  time multiplier times the slower of the player and target multipliers, clamped to
  0.01...1.
- A shot that names an `IMAD` starts it when its stage starts.

## Camera shake

`Game.ShakeCamera(source, strength, duration)` adds a wobble to the eye. The strength rule:

- Strength is clamped to 0 to 1, and 0 does nothing. No source means the player.
- With `d` the distance from the camera to the source, the near distance is
  `max(fCameraShakeDistFadeStart * strength, fCameraShakeDistMin)`, 2000 and 300.
- Within the near distance the full strength applies. Beyond it, up to near plus
  `fCameraShakeDistFadeDelta * strength` (2500), the strength is
  `strength * (1 - (d - near) / (2500 * strength))`, clamped to `fCameraShakeMultMin` (0) and 1.
  Farther away there is no shake.
- There is one shake at a time: a new call replaces the old one.
- The duration is the given value when above 0, else `fCameraShakeTime`, 1.25 s by default.
  `Skyrim.esm` overrides none of these settings.

Example: strength 0.5 at 1500 units has a near distance of 1000, so it shakes at
`0.5 * (1 - 500 / 1250) = 0.3`.
