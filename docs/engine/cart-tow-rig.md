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

1. It moves the horse. The horse takes the cart's three stored angles, but it is drawn with the
   heading only, and its own tilt from the next frame. It stands 200 units ahead of the cart's
   origin, on the cart's +Y axis, at its own height.
2. It sets the mass of every rigid body in the cart's model to 130. The inertia and the centre of
   mass stay as the file gives them, so the carriage keeps the inertia of a 12,000 kg body.
3. It builds the hitch, described below.
4. It turns off deactivation on every body of the cart.

## The cart's bodies

The model holds six bodies. All are dynamic, on the props layer.

| Body | Shape | Mass in the file |
| --- | --- | --- |
| Carriage, on the root node | 8 convex hulls | 12,000 |
| `FrontBar`, a beam across the front | 1 convex hull | 100 |
| Each of the 4 wheels | 1 convex hull of 72 points | 150 |

Each wheel hull is two rims of 36 points, 10 degrees apart: a 36-sided prism, rounded by a convex
shell of 3.5 units. The corners of the back wheels sit 51.96 units from the hull's centre, those
of the front wheels 43.53. With the shell, the wheels roll on a radius of about 55.4 at the back
and 47.0 at the front. Each hull's centre sits off its hinge axis: 0.36 units at the back and 0.45
at the front.

The file gives these physics values. Every body has restitution 0.4, box inertia, the quality
type for moving bodies, and a low deactivation level. Velocities are capped at 100 Havok units
a second (7,000 units a second; the file's 104.4 is cut on load) and 31.57 radians a second.

| Value | Carriage | Each wheel | `FrontBar` |
| --- | --- | --- | --- |
| Inertia, diagonal, Havok units | 19449, 7834, 23191 | back 64.2, 32.9, 32.9; front 46.5, 24.05, 24.05 | 92.93 on each axis |
| Centre of mass, from the body's origin, units | (2.7, -97.6, 121.4) | back (-1.3 or 2.8, 0, -0.36); front about (1.7, -0.4, 0.18) | (1.2, 0.4, -2.7) |
| Friction | 0.5 | back 100, front 0.5 | 0.5 |
| Linear damping | 0.0996 | | |
| Angular damping | 0.0498 | | |
| Allowed penetration, Havok units | 0.15 | | 0.15 |

The empty cells are the values the code replaces, below.

Five constraints from the file join them:

- Each back wheel turns on a free hinge about the cart's X axis, on the carriage body.
- Each front wheel turns on a free hinge about X, on `FrontBar`.
- `FrontBar` turns on a hinge about the vertical axis, on the carriage body, 52.7 units up. The
  hinge stops at 40 degrees each way and has a very small friction. So `FrontBar` is a turntable
  that steers the front axle.

Nothing drives the wheels. They roll only because the ground holds them by friction.

## What the code adds

- An anti-tip push. When the carriage's up axis leans sideways by more than about 45 degrees, or
  the carriage lies upside down, each physics step gives it an angular impulse of 500 about its
  forward axis.
- On every wheel: friction 100, linear damping 0.005, angular damping 0.01, an allowed penetration
  of about 0.3 Havok units, and an extra downward force of mass times 3.5 times 9.81 each step, so
  the wheels grip the ground.
- Damping of 0.01, linear and angular, on `FrontBar`.
- A helper body: a small sphere, radius 4, that follows the horse's `HorseSpine2` bone every frame.
  It is driven by the animation, not by forces. It is in the horse's collision group, on the
  "biped without controller" layer.
- The whole cart joins the horse's collision group, so the horse and the cart do not collide. The
  cart's own bodies (carriage, `FrontBar`, and wheels) do not collide with each other either. The
  joints do not turn this collision off; the shared group does.
- The cart still collides with other carts, other actors' character bodies, and other horses'
  helper spheres. It does not collide with ragdoll bodies, because the props layer does not meet
  the biped layer.
- The cart also collides with static and animated-static bodies, such as walls and the leaves of a
  gate. A gate's leaves are keyframed, so as they open they push the cart aside, and nothing pushes
  them back ([sequence doors](object-animation.md#sequence-doors)).
- The hitch: a joint from `FrontBar` to the helper. Its point on `FrontBar` is the tip of the
  shafts, about 210 units ahead of and 49 units above the turntable. The tip slides along a line
  through the helper: the `HorseSpine2` bone's Y axis, tilted 10 degrees about the bone's X axis,
  about 2 degrees from vertical in the horse's bind pose. It may slide 0.75 Havok units (52.5
  units) either way from the helper's centre, 105 units in all, with hard stops and no spring,
  motor, or friction. It cannot move across the line. Every rotation is free.

Nothing else acts on a tethered cart. No rule keeps the carriage level, limits how high a wheel
can climb, or breaks the hitch, and nothing tells the horse or its AI that the cart is blocked. The
horse feels no force from the cart: the hitch pulls the cart after the helper, which the horse's
animation drives, and the horse and the cart share a collision group. So a horse whose cart is
caught on a wall or a gate leaf keeps walking, and the solver drags the cart after it: along, turned,
pressed into the obstacle, or up it. The anti-tip push acts only past 45 degrees.

When the horse stops, the helper stops, and the hitch holds the shaft tip. No brake acts. The
cart loses its speed to wheel friction and damping.

The cart is never deactivated while it is tethered, because the tether turned deactivation off on
all its bodies. A standing horse's idle still moves the helper, and the part of that motion across
the hitch line still nudges the cart a little.

## How the cart moves up and down

The cart has no suspension, spring, or damper. Each wheel turns on a free hinge and is rigid in
the other five directions; the only give is the constraint solver's softness (4 iterations, a
correction factor of 0.6, and damping 1.0 per step). So the carriage moves up and down, pitches,
and rolls only by where its four wheels touch the ground:

| Source | Motion of the axle | How often |
| --- | --- | --- |
| The 36-sided wheel hulls | Up and down by R(1 - cos 5°): about 0.20 units at the back, 0.17 at the front | 36 times a turn: every 9.7 units rolled at the back and 8.2 at the front |
| The hull centres off their hinge axes | Up and down by about 0.36 at the back and 0.45 at the front, either way | Once a turn: every 348 units rolled at the back and 295 at the front |
| The terrain and the static collision under the wheels | The ground's own height | As the wheels cross the ground |

The left and right wheels have the same offset and start alike, so the off-centre hulls give heave
and pitch, not roll. The ground is the largest source. The wheels touch it as ordinary physics
bodies; the game makes no ground query for the cart. The axles are 215 units apart, so a 1-unit
height difference between them pitches the carriage about 0.27 degrees. The wheels of one axle are
146 to 153 units apart, so a 1-unit difference rolls it about 0.39 degrees.

The rest of the rig adds no bob:

- The hitch line is close to vertical and the tip slides freely along it, so the horse's gait does
  not lift or press the shafts. Only the motion across the line reaches the cart: the forward and
  back surge and the sideways sway. When the spine bone pitches, the line turns about the helper;
  the tip sits about 9 units from the helper's centre, so it moves less than a unit.
- In the bind pose the tip rests about 9 units below the helper, so it has about 43 units of travel
  down and 61 up. At a stop the horse lifts or presses the shafts and pitches the carriage with
  `FrontBar`. That takes a change of grade of about 10 degrees or more between the cart and the
  horse.
- `FrontBar` turns only about the vertical axis, so it holds the carriage's pitch and roll.
- The anti-tip push acts only past a 45 degree lean.

The carriage's inertia smooths its pitch and roll. It has the inertia of 12,000 kg and the mass of
130, so it turns about 92 times less readily than its mass suggests. A push at one axle mostly
lifts the whole carriage and tilts it only slowly. So pitch and roll lag behind the wheels.

When the wheels stop rolling, the bob stops. Contacts are inelastic at low speed and the damping is
small, so any rocking dies within a few physics steps.

### What it looks like

These sizes are estimated from the geometry and the values above, not measured, for a cart at
150 units a second:

| Motion | Size | Rate |
| --- | --- | --- |
| Buzz from the wheel facets | Under 0.2 units | About 15 to 18 bumps a second, seen through 60 physics steps a second, so 3 or 4 samples a bump |
| Heave from the off-centre hulls | About 0.4 units either way, pitch about 0.1 to 0.2 degrees | 0.4 to 0.5 a second |
| The ground | A few units of height and a few degrees of pitch; roll about 1 degree or less on a road | As the wheels cross slope changes of the 128-unit land grid: about 1 to 2 a second per axle |
| Lag of pitch and roll behind the wheels | About 0.1 to 0.3 s | |

### The physics step

The world steps 1/60 s at a time, times the game's time multiplier, at most 3 steps a frame. A
frame's physics time is capped at 0.05 s; the rest carries over, as does the time of a frame
shorter than 0.001 s, which runs no step. A second, complex mode steps 1/30 s, at most once a
frame. Gravity is (0, 0, -9.81) Havok units a second squared, about -687 units.

The cart's 3D and the rider's root take the carriage body's pose at the end of the last step.
Nothing interpolates between steps and nothing smooths the pose. So the cart judders when the frame
rate is not 60: above 60 some frames repeat a pose, and between 30 and 60 frames alternate between
1 and 2 steps. A seated player's view rides with the cart, so the judder shows as the scenery and
the horse stepping against the view ([camera on a vehicle](vehicle-camera.md#why-the-view-bobs)).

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
bounce: it has none of the [motion above](#how-the-cart-moves-up-and-down).

OpenSky's wheels find the ground by a probe from above, not by contact. Each wheel's probe starts
at most 64 units above the plane the wheels stood on in the last frame. So a wheel pushed into a
gate post or a wall stays on the road and does not jump onto the top of the post. In the game the
same wheel would press against the post's side, and the solver would drag the cart along or up
it. The 64 units are OpenSky's choice.
