---
type: Subsystem
title: Kill cam, cinematic camera, and camera shake
description: How OpenSky decides a kill cam, plays a shot on the eye, and shakes the camera.
tags: [engine, camera, combat]
---

# Kill cam, cinematic camera, and camera shake

The game's rules are on [the Skyrim page](../../skyrim/camera/kill-cam.md).

## When it plays

OpenSky learns of a death in the ragdoll death sweep, which does not record the killer, so it treats
the player as the attacker of every hostile death. The roll against `fKillCamBaseOdds` stands in for
the game's kill cam frequency option.

## Playing a shot

OpenSky turns the track by the
actor's heading and adds the actor's position.

The game draws no radial blur during a glide, and nor does OpenSky.

The eye goes through the dialogue camera's collision probe, so it does not end inside a
wall.

The cinematic pose writes on top of the active camera mode, like the
[dialogue camera](dialogue.md). When it ends, the player's own view comes back.
A cinematic pose outranks a dialogue pose.

## Camera shake

The shake is three sine waves that
fade to zero over the duration. Full strength moves the eye by up to 6 units; that size is
OpenSky's own.

OpenSky follows the game's rule and reads the five settings from the install. An animation's
`CameraShake` event uses `fCameraShakeTime`.

The shake adds to whatever pose is active: the player camera, the dialogue camera, or a
kill cam. `Game.ForceFirstPerson` and `Game.ForceThirdPerson` set the camera mode directly.

OpenSky's choice: the shot looks at a point 96 units above the actor's feet, times its scale,
and one frame steps the shot by at most 0.1 s, so a stall does not skip a stage. An actor's
middle, for the target percent, is half its capsule height above its feet. The near target
distance is measured to the target's chest, not to a chosen body part. An early end, at the aim
point or near the target, still waits for the shot's min time.
