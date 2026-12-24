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
  light's second view looks along -X.
- A spot view is square and symmetric. Its half-angle is FOV / 2, clamped to 1 to 160 degrees.
  Its near plane is the base `LIGH` near-clip value as stored, with no minimum and no fallback;
  `XLIG` does not change it. Its far plane is the light's current radius (base or `XRDS`), at
  least 0.1, read again each frame.
- A paraboloid view has no near plane. It stores distance / radius
  ([the paraboloid map](#the-paraboloid-map)).
- All views of one light share one layer of the shadow-map array, of the shadow-map resolution
  setting (default 2048). A hemisphere uses the whole layer; an omni light uses two halves, each
  the full width and half the height. The upper half looks along +X, the lower half along -X.
- The `XLIG` shadow depth bias (default 1.0) is scaled and then subtracted in the depth compare
  ([the depth bias](#the-depth-bias)).

#### The paraboloid map

A paraboloid map shows half of all directions in one disc. The centre of the disc is the light's
forward axis, and the rim is the plane at right angles to it. Take the vector from the light to a
point, in the light's own axes: `f` forward (local +X), `u` up (local +Y), and `r` right (local
+Z). `d` is the length of that vector.

```text
x     = (r / d) / (1 + f / d)       -1 to 1 on the front half
y     = (u / d) / (1 + f / d)
depth = d / radius
```

The second view of an omni light uses `-f` for `f` and `-r` for `r`, as a viewer who looks
backwards sees it. Up stays up. The place in the light's layer, with `v` going down:

| View | u | v |
| --- | --- | --- |
| Hemisphere | `0.5 + x / 2` | `0.5 - y / 2` |
| Omni, +X | `0.5 + x / 2` | `(0.5 - y / 2) / 2` |
| Omni, -X | `0.5 + x / 2` | `0.5 + (0.5 - y / 2) / 2` |

Example: the radius is 1000 and the point is at `f` 300, `r` 300, `u` 100. Then `d` is 435.9 and
the depth 0.436. `x` is 0.408 and `y` 0.136. In a hemisphere map that is `u` 0.704, `v` 0.432. In
an omni map it is `u` 0.704, `v` 0.216.

The game computes a caster and a receiver in different ways:

- **Caster:** `x`, `y`, and the depth are computed at each vertex, then run in a straight line over
  the triangle. So a large triangle near the light gets a wrong shape, place, and depth. Example:
  an edge runs from `r` -600 to `r` 600, with `f` 100 and `u` 300. Its middle is drawn at depth
  0.678, but its real depth is 0.316.
- **Caster past the radius:** the depth is not clamped, so that part of the triangle is cut away.
- **Caster behind the view's plane:** the forward distance runs over the triangle too, in game
  units. A pixel more than 1 unit behind the plane is thrown away. So the two views of an omni
  light both draw a strip 2 units thick.
- **Receiver:** the same formulas, exact at each pixel. An omni light uses the -X view only when
  `f` is below -1. Example: a point at `f` -0.5 still reads the +X view.

The limit of 1 unit does not grow with the radius.

An object is skipped when its bounding sphere does not touch the light's sphere. A hemisphere light
also skips an object that is wholly behind its plane; this test compares with the plane itself,
without the 1 unit.

#### What casts into a paraboloid view

- A skinned actor casts, with the skin applied before the mapping. A tree casts with its wind
  movement.
- An alpha-tested shape casts with its holes: the texture's alpha times the vertex alpha is
  compared with the shape's own threshold.
- The `Cast_Shadows` flag of the shape is not tested. A shape without the flag still casts here.
- The land of a loaded cell casts, also with the game's setting for land shadows off.
- These cast nothing: distant land, distant objects, distant trees, an alpha-blended shape, a shape
  whose material alpha times its fade is below 1, a refraction shape, an effect shader shape,
  water, the sky, and blood splatter. A few blended decals that write depth do cast, with an alpha
  test.

#### The depth bias

The stored bias value is first multiplied by 0.00025. For an omni light, all depths are shares of
the light's radius:

```text
receiver depth = distance from the light / radius, held in 0 to 1
bias           = bias value * 0.00025
lit when         stored depth >= receiver depth - bias
```

The test reads one point of the shadow map, with no smoothing. Drawing the casters adds no bias of
its own. So the bias in world units grows with
the radius. Example: the default of 1.0 with a radius of 1000 gives 0.25 units along the light's
ray.

#### The lit share

How a receiver is lit by a shadow light, before the fade below:

| Light | Lit share |
| --- | --- |
| Spot | `1 - r^e`, or 0 when `r > 1` or in shadow. `r` is the tangent of the angle off the axis / the tangent of the half FOV, so the edge is a circle. `e` is the `LIGH` falloff exponent; 0 reads as 1, a linear edge. A receiver behind the spot fails the depth test: 0 |
| Hemisphere | Over 1 unit behind the plane 1: fully lit. Elsewhere, the shadow test |
| Omni | The shadow test of the view it falls in |

The lit share is multiplied by `1 - (d / D)^16`, where `d` is the receiver's distance from the
camera and `D` the shadow distance setting: 8000 outdoors and 3000 indoors by default. Each frame
a light casts only when it touches the camera frustum and `(distance^2 - radius^2) x LOD factor`
is below `D^2`. A reference with the Never Fades flag gets neither the fade nor the distance cut.
Example: indoors, a receiver 1500 units from the camera keeps `1 - 0.5^16`, almost all of its
light; at 2900 units it keeps `1 - 0.967^16`, about 42 %.
