---
type: Game Behaviour
title: Player camera
description: The first-person and third-person camera modes, the Toggle POV key and the mouse wheel, and the look pitch limits.
tags: [engine, camera, player, rendering, locomotion]
---

# Player camera

## Camera modes

The game's first-person eye is the `Camera1st [Cam1]` node of the first-person skeleton, not a
capsule eye height ([first person](first-person.md#anchoring-the-rig)).

### Toggle POV and the mouse wheel

The game's Toggle POV key tells a tap from a hold. `f1st3rdSwitchDelay` is 0.25 s and
`fTogglePOVDelay` is 0 s; no data file sets either. The third-person camera has a zoom from -0.2,
the closest, to 1, the farthest. Its distance from the player is `155 + zoom * (600 - 155)`: about
66 units at -0.2 and 600 at 1. The zoom glides toward its target at 0.8 a second.

From first person, while a view switch is allowed:

- A tap, released before 0.25 s, goes to third person. The camera starts at the closest zoom and
  glides out to the zoom saved from the last time in third person.
- A hold of 0.25 s or more goes to third person at once, at the closest zoom. The release then
  does nothing.
- Zoom out on the wheel goes to third person and stays at the closest zoom.

From third person, while the key is held and the player's movement speed is exactly 0, the hold
mode runs: look up and down changes the target zoom by 0.05 times the input, within -0.2 to 1,
and look left and right turns the camera around the player by 3 times the input times the frame
time. The game adds up the zoom change made during the hold. On release the view goes back to
first person when that change is exactly 0, or when an INI switch to return from the vanity view
is on (it is off by default) and the hold lasted more than 0.25 s. So a short tap with no zoom goes
to first person. The switch saves the current zoom, sets the target to -0.2, and becomes first
person when the zoom gets there, if the camera's target is the player.

Without the key, each wheel step in third person moves the target zoom by 0.075, within -0.2 to 1.
Zooming in at the closest zoom switches to first person at once, under the same conditions as
the release. A flying mount uses its own minimum distance and a multiplier on the maximum.

The key and the switch are ignored when camera switching is off in the control map or a script
has turned the POV switch off (`DisablePlayerControls`), while the player is knocked down or a
ragdoll, and on a flying mount. In the horse and dragon camera states the release is swallowed,
so the view does not switch there; on a horse the camera's target is the horse, so the zoom-in
switch does not happen either. Neither the key nor the wheel checks for furniture or carts.

## Pitch limits and the first-person spring

In the game the look pitch is held within 90 degrees up and down. While the player sits (sit state 1
to 4), the limit down is 40 degrees. A mounted player has other limits
([riding](../world/riding.md#steering)). On foot the first-person eye trails the body on a damped
spring, so a step does not jerk the view; [camera on a
vehicle](vehicle-camera.md#the-first-person-spring) gives its numbers.
