---
type: Game Behaviour
title: Shadows
description: How the game draws the sun's shadows, focus shadows for nearby actors, and shadows
  for lights - the views, the depth bias, the soft edge, and the distance fade.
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

## Sun shadows

The sun's shadow map is split into slices of the view, called cascades. The settings:

| Value | Default |
| --- | --- |
| Number of cascades | 2 |
| Map size of each | 2048 x 2048 |
| Shadow distance, outdoors and indoors | 8000 and 3000 |
| First slice | 1250 |
| Overlap of two slices | 100 |
| Bias value | 60, outdoors and indoors |

The quality files set the outdoor distance to 3000 (low and medium), 8000 (high), or 10000 (ultra).

### The slices

- The first slice's share is the smaller of the first slice setting, at least 500, and the shadow
  distance / the number of cascades, divided by the shadow distance. The other shares are spread
  evenly up to 1.
- A slice of share `f` ends at the mean of `near + (far - near) * f` and `near * (far / near)^f`,
  plus the overlap. Example: with 2 cascades and a distance of 8000 the first ends at about 750,
  the last at about 8100.
- Each view is a square parallel view along the sun, with its eye 15000 units back from the camera.
  It moves in whole texels.
- The views look along a copy of the sun's direction. While the camera stands still, the copy is
  renewed every 0.1 seconds of real time. On a frame where the camera moved more than 0.01 units it
  is renewed at once. The light on surfaces uses the sun's true direction.
- The near and far planes fit the slice's 8 corners, and together leave about 40 units of room. A
  caster between the eye and the near plane is flattened onto that plane, so it still casts.
- Drawing the casters adds no depth bias. The back faces are left out, except on a two-sided
  shape.

### The test

A point is lit when `depth - bias < stored depth`. Depth runs in a straight line from 0 at the near
plane to 1 at the far plane, so a bias is a share of that range:

```text
first cascade   bias = 60 * 0.00025 * 0.3 = 0.0045
other cascades  bias = 60 / 12000         = 0.005
```

Example: a first slice that is 1000 units long along the sun gets about 4.7 units of bias. A second
slice of 10000 units gets about 50. No bias depends on the angle of the surface.

One test is the mean of 16 fixed points in a square of the map, up to 4 texels from the middle each
way. Each point is itself a blend of 4 texels. The points do not turn or change per pixel.

In the overlap of two cascades both are tested, and the results blend on a smooth curve. The
cascade is chosen by the depth along the view, and past the last slice everything is lit.

### The sunbeams

[Volumetric light](post-effects.md#volumetric-light) tests the cascades in its own way:

- Each cell of its grid reads one point, lit or dark.
- The bias is 0.01 in the first cascade and 0 in the later ones.
- Two cascades do not blend, and the shadow does not fade with the distance. Past the last slice the
  air is lit.
- A second map is tested too, and a cell is lit only when both say so. That map also holds the
  objects without the cast-shadow flag.

### The actor's own map

A [focus shadow](#focus-shadows) falls only on the actor it belongs to. Only that actor's model
draws into the map, and only that actor's pixels read it. Its shadow on the ground comes from the
cascades.

- The bias is 3 times that of the cascade the pixel is in: 0.0135 in the first, and 0.015 from the
  start of the overlap. It is a share of the view's range of `2.1 r`. Example: an `r` of 80 gives
  2.3 units.
- The 16 points are the same, but moved 2 texels toward larger `u` and `v`, so they reach from -2
  to 6 texels.
- The result is `1 + strength * (lit - 1)`. The darker of it and the cascades counts.

### The mask

The cascades and the focus shadows make one mask with the size of the screen. Last, it fades with
the distance `d` from the camera, where `D` is the shadow distance:

```text
mask = 1 + (lit - 1) * (1 - (d / D)^16)
```

The mask multiplies every part of the sun's light: diffuse, highlight, soft, rim, and back light.
Skin and hair use the same mask as anything else. Only the ambient light and the character light,
which has no shadow, brighten a face in the shade.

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

So for an omni light the bias in world units grows with the radius. Example: the default of 1.0
with a radius of 1000 gives 0.25 units along the light's ray.

A spotlight takes the same amount off its perspective depth. `z` is the distance along the axis, `n`
the near clip, and `f` the radius:

```text
depth = f * (z - n) / (z * (f - n))
lit when stored depth > depth - bias value * 0.00025
```

So its bias in world units grows with the square of the distance. Example: with a bias value of 1.0,
a near clip of 10, and a radius of 1000, it is about 0.25 units at a distance of 100, 6 at 500, and
20 at 900.

Drawing the casters adds no bias, and no light moves the receiver along its normal.

The test is the mean of the same [16 points](#the-test) as for the sun, up to 4 texels from the
middle, so a shadow's edge is soft. For an omni light, a point whose up-down offset would cross into
the other half of the layer drops that offset.

#### The lit share

How a receiver is lit by a shadow light, before the fade below. The shadow test gives 0 to 1:

| Light | Lit share |
| --- | --- |
| Spot | `1 - r^e` times the shadow test, or 0 when `r > 1`. `r` is the tangent of the angle off the axis / the tangent of the half FOV, so the edge is a circle. `e` is the `LIGH` falloff exponent; 0 reads as 1, a linear edge. A receiver behind the spot fails the depth test: 0 |
| Hemisphere | Over 1 unit behind the plane 1: fully lit. Elsewhere, the shadow test |
| Omni | The shadow test of the view it falls in |

The lit share is multiplied by `1 - (d / D)^16`, where `d` is the receiver's distance from the
camera and `D` the shadow distance setting: 8000 outdoors and 3000 indoors by default. Each frame
a light casts only when it touches the camera frustum and `(distance^2 - radius^2) x LOD factor`
is below `D^2`. A reference with the Never Fades flag gets neither the fade nor the distance cut.
Example: indoors, a receiver 1500 units from the camera keeps `1 - 0.5^16`, almost all of its
light; at 2900 units it keeps `1 - 0.967^16`, about 42 %.
