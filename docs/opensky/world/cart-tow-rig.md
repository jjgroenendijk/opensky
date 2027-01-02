---
type: Subsystem
title: The simulated cart tow rig
description: How OpenSky builds and steps the bodies and joints of a cart that a horse tows.
tags: [engine, physics, actors]
---

# The simulated cart tow rig

The game's rig is on [the Skyrim page](../../skyrim/world/cart-tow-rig.md).

OpenSky builds the rig from the cart's own model: every rigid body with its shapes, mass, and
inertia, and every hinge between two of them. It finds the parts by what they are:

- The front bar is the body of the `FrontBar` node, and the carriage is the body that holds it on a
  limited hinge. A model without that pair is no cart.
- A wheel is a body whose node name starts with `Wheel`.

The tether then sets the values the Skyrim page lists: the mass of 130, the wheels' friction and
damping, and the front bar's damping. The inertia stays as the file gives it.

## The step

The rig has its own step of 1/60 s, at most three a frame. The time that is left carries over to
the next frame. The same solver as for ragdolls and loose objects moves the bodies, so contacts and
joints behave alike everywhere. Three rules are the cart's own:

- The helper on the horse is a body that nothing can move. Each step puts it between the bone's
  places in the last frame and in this one, with the speed of that move.
- The hitch is a joint that slides: the shaft tip moves along a line fixed to the helper, up to a
  stop on either side, and can turn freely. The solver takes away only the speed across the line.
- A wheel gets its extra downward force as 4.5 times gravity, and a carriage that leans past the
  limit gets the anti-tip turn before each step.

The cart collides with the static world, the terrain, and the other carts. The carts of its
own link group are left out. Its bodies do not meet each
other.
