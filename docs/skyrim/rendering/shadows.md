---
type: Game Behaviour
title: Shadows
description: How the game draws focus shadows for nearby actors and shadows for lights: the kind
  of view by angle, view planes, the lit share of a receiver, and the distance fade.
tags: [rendering, shadows]
---

# Shadows

## Focus shadows

The game's `[Display] iNumFocusShadow` gives up to 4 actors their own sharp shadow map:

- The actors within 450 units of the camera, nearest first, get one map each.
- The shadow is at full strength while the actor is within 225 units, so while the squared
  distance is under a quarter of 450 squared. Past that it falls in a straight line with the
  squared distance, to 0 at 450 units.
- The map is `min(iShadowMapResolution, 50 * 2^max((1800 - d) / 450, 0))` texels a side at
  distance `d`: 800 at the camera, halving every 450 units, 50 at 1,800 units or more.
- The view is orthographic along the sun, `r` to each side of the centre of the actor's bounds,
  where `r` is the bounds' radius. Its eye is `1.1 r` from the centre toward the sun, its near
  plane `0.1 r` and its far plane `2.2 r`.

## Point light shadows

A `LIGH` record with the shadow hemisphere, shadow omnidirectional, or shadow spotlight
type ([CK wiki "Light"](https://ck.uesp.net/wiki/Light)) casts shadows.

### What the game draws

The light's angle picks the kind of view, not its type flag. A spotlight's angle is
`(FOV + XLIG FOV offset) * pi / 180`, the full cone; a `LIGH` FOV of 0 reads as 90. A
hemisphere's angle is pi and an omni light's 2 pi.

```mermaid
flowchart LR
  A[angle] --> B{below pi?}
  B -- yes --> S[one perspective view]
  B -- no --> C{below 2 pi?}
  C -- yes --> H[one paraboloid: a hemisphere]
  C -- no --> O[two paraboloids: omni]
```

So a spotlight whose FOV plus offset reaches 180 degrees casts as a hemisphere.

- Every view faces the light node's local +X axis. For a light the game places, that is the
  reference's +X after its rotation; a light node inside a model adds its own rotation. An omni
  light's second view faces -X, with its up axis flipped.
- A spot view is square and symmetric. Its half-angle is FOV / 2, clamped to 1 to 160 degrees.
  Its near plane is the base `LIGH` near-clip value as stored, with no minimum and no fallback;
  `XLIG` does not change it. Its far plane is the light's current radius (base or `XRDS`), at
  least 0.1, read again each frame.
- A paraboloid view has no near plane. It stores distance / radius, clamped to 0 to 1. Fragments
  behind the half being drawn are thrown away.
- All views of one light share one layer of the shadow-map array, of the shadow-map resolution
  setting (default 2048). A hemisphere uses the whole layer; an omni light uses two halves, each
  the full width and half the height.
- The `XLIG` shadow depth bias (default 1.0) is scaled and then subtracted in the depth compare
  ([the depth bias](#the-depth-bias)).

#### The depth bias

The stored bias value is first multiplied by 0.00025. For an omni light, all depths are shares of
the light's radius:

```text
receiver depth = distance from the light / radius, held in 0 to 1
bias           = bias value * 0.00025
lit when         stored depth >= receiver depth - bias
```

The test reads one point of the shadow map, with no smoothing. So the bias in world units grows with
the radius. Example: the default of 1.0 with a radius of 1000 gives 0.25 units along the light's
ray.

#### The lit share

How a receiver is lit by a shadow light, before the fade below:

| Light | Lit share |
| --- | --- |
| Spot | `1 - r^e`, or 0 when `r > 1` or in shadow. `r` is the tangent of the angle off the axis / the tangent of the half FOV, so the edge is a circle. `e` is the `LIGH` falloff exponent; 0 reads as 1, a linear edge. A receiver behind the spot fails the depth test: 0 |
| Hemisphere | 1 behind the hemisphere: fully lit, no shadow. In front, the shadow test |
| Omni | The shadow test of the half it falls in |

The lit share is multiplied by `1 - (d / D)^16`, where `d` is the receiver's distance from the
camera and `D` the shadow distance setting: 8000 outdoors and 3000 indoors by default. Each frame
a light casts only when it touches the camera frustum and `(distance^2 - radius^2) x LOD factor`
is below `D^2`. A reference with the Never Fades flag gets neither the fade nor the distance cut.
Example: indoors, a receiver 1500 units from the camera keeps `1 - 0.5^16`, almost all of its
light; at 2900 units it keeps `1 - 0.967^16`, about 42 %.
