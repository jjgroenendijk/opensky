---
type: Subsystem
title: Player camera and body
description: The fly, first-person, and third-person camera modes, the third-person framing and
  where each number comes from, collision zoom, and the rendered player body.
tags: [engine, camera, player, rendering, locomotion]
---

# Player camera and body

The player capsule is on the [walk mode](walk-mode.md) page. This page covers where the eye
is, and how the player's body is drawn.

## Camera modes

There are three modes: fly, walk (first person), and third person. `F` (Toggle POV) and the mouse
wheel switch first and third person by the game's rules below. Fly is OpenSky's own mode: `F` in fly
mode goes to walk mode, and `openskycli game debug camera fly` goes back to it. A new game frames
the third-person camera at the old fixed distance, about 167 units, until the player zooms. The game's
first-person eye is the `Camera1st [Cam1]` node of the first-person skeleton, not a capsule eye
height ([first person](first-person.md#anchoring-the-rig)).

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

First and third person are the same simulated player: one capsule, one movement bridge, and one
behavior graph. Only the eye differs. Everything that needs a player (the use-key ray, the trigger
capsule, the movement state) asks "is the player in control?", not "is this walk mode?". So third
person keeps all of it.

Switching between the two player modes does not move the capsule. Only entering from fly places it
under the current eye. Placing it on every key press would move the player by the orbit distance
each time. The placement stands the feet on the highest ground below the eye: a collision floor or
the terrain, searched up to 16,384 units down. A fly camera far above the ground therefore lands
on it instead of falling. A spot under the world stands on the highest surface above it: under
the terrain, or with a surface above and no ground within 4,096 units below, such as below a
city's streets (OpenSky's choice). Water deep enough to start a swim floats the player at the
resting depth of a swimmer
([ground and water contact](ground-and-water-contact.md#water)). A teleport ends with the
same placement. A teleport by cell grid stands on the higher of the terrain and the highest collision
surface at the cell centre, because a city worldspace hides its terrain far below the streets.

The dialogue camera is not a fourth mode. It overrides the view on top of the current mode and
gives it back ([dialogue camera](dialogue-camera.md)). Two rules read the override, not the
mode, because it moves the eye out of the player's head in any mode:

- The first-person arms are hidden, because the camera is no longer the player's own. In first
  person the body stays hidden too, as in the game: the eye is just behind the head, so the head
  and helmet would fill the view. Only a camera that frames the player, such as the
  [race menu](race-menu.md) portrait, draws the body in first person.
- The shared world field of view is used, not the first-person one, so every conversation is framed
  alike.

## Third-person framing

The third-person camera is pure math over the capsule pose and the look angles. It integrates
nothing, so switching modes changes where the eye is, not where the player looks.

The numbers vanilla's camera uses are not in the data. `Skyrim.esm` has no `fOverShoulder*`,
`fVanityMode*`, or `fMouseWheelZoom*` setting, and the shipped `Skyrim_Default.ini` has no
`[Camera]` section. Those values are in the game executable and in the user's own `My Games`
profile, and OpenSky reads neither. So the framing comes from the capsule and the vertical field of
view:

| Quantity | Value | Source |
| --- | --- | --- |
| Pivot height | 112 units | The capsule's eye height. The first-person eye is 8.5 units higher, on `Camera1st` |
| Fill fraction | 0.6 | Chosen, not measured: the one taste decision, made once |
| Orbit distance | about 167 units | `(height / 2 / fill) / tan(fov / 2)` for a 128-unit capsule at a 65 degree vertical field of view |
| Shoulder offset | 24 units | A little wider than the 18-unit capsule radius, the shoulder line |
| Collision radius | about 16.4 units | The distance from the eye to a corner of the 10-unit near plane at 16:9, so the near plane never cuts a wall the probe cleared |
| Minimum distance | 24 units | The shoulder offset, so a squeezed camera still sits outside the capsule |

Sharing the pivot with first person means both modes agree on what is in the middle of the screen.
The orbit is a sphere: pitch raises the eye and shortens its horizontal reach at the same radius.

## Pitch limits and the first-person spring

In the game the look pitch is held within 90 degrees up and down. While the player sits (sit state 1
to 4), the limit down is 40 degrees. A mounted player has other limits
([riding](riding.md#steering)). On foot the first-person eye trails the body on a damped spring, so
a step does not jerk the view; [camera on a vehicle](vehicle-camera.md#the-first-person-spring)
gives its numbers. OpenSky holds a seated player's look down at `fSittingMaxLookingDown`, 40 by
default. OpenSky's spring keeps the leftover offset by those shares, resets on a jump of more than
300 units, and has no trail above 500 units a second across the ground. It does not use the velocity
damping.

## Collision zoom

The camera collides through the same collider the capsule uses, so it sees exactly the shapes the
player does. A small probe capsule moves from the pivot along the offset line in steps of half its
radius. It stops before the first step the collider pushes off the line. The probe does not slide:
a slide along a slanted wall, read back as a distance on the line, would put the eye behind the
wall. A teleport resets the zoom.

The dialogue camera uses the same probe. Two copies would sooner or later disagree about what a
wall does to an eye.

## The player body

The player resolves through the same template and appearance code as a placed `ACHR`
([actor resolution](actor-resolution.md)). So slot masking, FaceGen, and equipment work with
no second copy. Two things differ:

- The base record is named directly: `Skyrim.esm` `NPC_` `00000007`, editor ID `Player`. The player
  has no `ACHR` to read it from. `openskycli actor appearance --npc 00000007` resolves it to a
  skeleton, an iron outfit, and a FaceGen head.
- The transform comes from the character controller, not from a record.

The meshes are assembled on the cell build queue, because the builder and its mesh and texture
caches live there ([concurrency](../decisions/concurrency.md)). An equipment or face change sends a
request with a new generation number. The frame drains the finished assembly, binds it to the
graph's skeleton and pose, and shows it. A result for an older generation is dropped, so moving a
race menu slider quickly shows only the last face.

The body does not belong to a cell. Scene changes replace every cell's draw list several times a
minute, and the player is what the cells move around. So the renderer holds the body itself, adds
its draw groups to the scene pass and the shadow pass at encode time, and adds its GPU memory to the
residency set once.

Skinned geometry is placed twice: by the draw's model matrix and by the bone palette. The palette is
the pose in skeleton space, so the world placement is the model matrix. So the draw groups are
rebuilt when the transform changes. That is grouping the few meshes of one actor, with no allocation
and no upload, by the same rule as every other placement. A standing player costs one matrix compare
per frame.

The world transform is `translation(feet) * rotationZ(yaw - pi/2)`. The quarter turn is the actor
convention. An `ACHR`'s `angleZ` is measured clockwise from north, and placement applies
`rotationZ(-angleZ)`. So an actor at `angleZ` 0 is not rotated and faces +Y, which is how character
meshes are built. Walk mode yaw is measured counterclockwise from +X.

First person does not draw the body, because the eye is inside its head. It draws the `_1stperson`
arms instead, on a second skeleton at the eye, driven by a second graph
([first person](first-person.md)). Fly mode draws the body, so a developer can fly around
the character. The body casts its shadow in every player mode, first person included.

The pose comes from the behavior graph ([actor animation](actor-animation.md)). The graph is
the vanilla `0_master.hkx`, with the character skeleton from `skeleton.hkx` and clips loaded on
demand from the animation archive. It is attached to the running movement bridge once the scene
provider exists. A bridge with no graph is a supported setup and queues nothing.

The wiring watches the resulting set, not any one caller.
