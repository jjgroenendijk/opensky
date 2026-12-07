---
type: Subsystem
title: The game's cart tow rig
description: How the game joins a towed cart to its horse with physics bodies and constraints, and
  which parts OpenSky follows.
tags: [engine, physics, actors]
---

# The game's cart tow rig

In the game, `TetherToHorse` turns a cart into a set of physics bodies that the horse pulls. This
page records how, so the [vehicles](vehicles.md) page can say where OpenSky differs.

Source: a clean-room read of `SkyrimSE.exe` and of
`meshes\furniture\prisonercarriage\prisonercarriage01.nif` on the install, 2026-11-07. One Havok
unit is about 70 game units. Masses are in Havok kilograms.

## When the tether starts

`TetherToHorse(horse)` on the cart queues a task. The task does three things, in this order:

1. It moves the horse. The horse takes the cart's heading. It stands 200 units ahead of the cart's
   origin, on the cart's +Y axis, at its own height.
2. It sets the mass of every rigid body in the cart's model to 130.
3. It builds the hitch, described below.

## The cart's bodies

The model holds six bodies. All are dynamic, on the props layer.

| Body | Shape | Mass in the file |
| --- | --- | --- |
| Carriage, on the root node | 8 convex hulls | 12,000 |
| `FrontBar`, a beam across the front | 1 convex hull | 100 |
| Each of the 4 wheels | 1 convex hull of 72 points | 150 |

The back wheels have a radius of about 52 units, the front ones about 43.5.

Five constraints from the file join them:

- Each back wheel turns on a free hinge about the cart's X axis, on the carriage body.
- Each front wheel turns on a free hinge about X, on `FrontBar`.
- `FrontBar` turns on a hinge about the vertical axis, on the carriage body, 52.7 units up. The
  hinge stops at 40 degrees each way and has a very small friction. So `FrontBar` is a turntable
  that steers the front axle.

Nothing drives the wheels. They roll only because the ground holds them by friction.

## What the code adds

- An anti-tip push. When the carriage rolls more than about 45 degrees, or lies upside down, each
  physics step pushes it back upright about its forward axis.
- On every wheel: friction 100, small linear and angular damping, and an extra downward force of
  3.5 times gravity, so the wheels grip the ground.
- Small damping on `FrontBar`.
- A helper body: a small sphere, radius 4, that follows the horse's `HorseSpine2` bone every frame.
  It is driven by the animation, not by forces. It is in the horse's collision group, on the
  "biped without controller" layer.
- The whole cart joins the horse's collision group, so the horse and the cart do not collide. The
  cart's own bodies (carriage, `FrontBar`, and wheels) do not collide with each other either. The
  joints do not turn this collision off; the shared group does.
- The cart still collides with other carts, other actors' character bodies, and other horses'
  helper spheres. It does not collide with ragdoll bodies, because the props layer does not meet
  the biped layer.
- The hitch: a joint from `FrontBar` to the helper. Its point on `FrontBar` is the tip of the
  shafts, about 210 units ahead of and 49 units above the turntable. The tip may slide about 52
  units along an axis close to vertical. It cannot move sideways or forward and back from the
  spine. Every rotation is free.

When the horse stops, the helper stops, and the hitch holds the shaft tip. No brake acts. The
cart loses its speed to wheel friction and damping.

Nothing keeps the cart awake on purpose, and nothing puts it to sleep on purpose, so the physics
engine's normal sleep rule applies. A walking horse moves the helper, and that, or contact from a
moving body, wakes the cart. Whether a standing horse's helper lets the cart sleep is not known.

## The harness and the shafts

The harness bones `HarnessLeftBone` and `HarnessRightBone` come from the horse's harness mesh,
`actors\horse\character assets\harness.nif`. They are not in the horse's skeleton. The game moves
them under the cart's `FrontHorseCarriage01` node, at (±50, 163, 13). So the harness is drawn
hanging from the shafts. This changes only the picture.

Each frame the game turns `FrontHorseCarriage01`, the shafts, from its own place toward a point 20
units below `HorseSpine2`. This also changes only the picture.

## The lag in the game

The second cart of the opening ride, `MQ101Cart2Ref`, and its horse were sampled in the game on
every frame, from the first move to the stop in Helgen. The distance is from the cart's position
to the horse's position.

| Moment | Distance |
| --- | --- |
| Standing, after `TetherToHorse` and before the first move | 209.9 units |
| 0.6 s after the horse starts (the horse reaches 165 units per second in that time) | 216 to 218 |
| Moving at 120 to 190 units per second, mean of the ride | 217, with a spread of 7.5 either way |
| Smallest and largest on rough ground | 185 and 254 |
| Standing, after the stop in Helgen | 218.2 |

So the cart falls about 8 units behind a horse that starts, and keeps that lag at every speed:
the lag does not grow with the speed. The horse stops from 125 units per second in about 0.4 s.
The cart's speed follows the horse's within about 0.1 s, the distance changes by less than
2 units during the stop, and the cart then stands with the line still stretched. It does not roll
on toward the horse, and it does not settle back to 209.9. The rough-ground spread comes and goes
within a second.

## What OpenSky follows

OpenSky does not build these bodies and joints. It moves the cart as a trailer on a tow line with
play, and wheels with friction, instead ([vehicles](vehicles.md#towing)). From this rig it takes
the horse's placement at the start of the tether, the front axle's 40 degree limit, and the
result of the hitch: the cart lags by 8 units, stops with its horse, and sways, and the shaft tip
stays near the horse. OpenSky tethers the horse 200 units ahead, not 209.9, and its cart does not
bounce on rough ground.
