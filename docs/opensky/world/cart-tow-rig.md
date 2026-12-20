---
type: Subsystem
title: What OpenSky follows of the cart tow rig
description: Which parts of the game's cart tow rig OpenSky follows, and how its wheels find the ground.
tags: [engine, physics, actors]
---

# What OpenSky follows of the cart tow rig

The game's rig is on [the Skyrim page](../../skyrim/world/cart-tow-rig.md).

## What OpenSky follows

OpenSky moves the cart as a trailer on a tow line with
play, and wheels with friction ([vehicles](vehicles.md#towing)). From this rig it takes
the horse's placement at the start of the tether, the front axle's 40 degree limit, and the
result of the hitch: the cart lags by 8 units, stops with its horse, and sways, and the shaft tip
stays near the horse.

OpenSky's wheels find the ground by a probe from above, not by contact. Each wheel's probe starts at
most 64 units above the plane the wheels stood on in the last frame. So a wheel pushed into a gate
post or a wall stays on the road and does not jump onto the top of the post. The 64 units are
OpenSky's choice.
