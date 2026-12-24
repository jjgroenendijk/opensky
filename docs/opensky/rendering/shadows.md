---
type: Subsystem
title: Cascaded sun shadows
description: The depth-only cascade pre-pass - cascade fitting and texel snapping, the clamp to
  resident casters, per-cascade caster culling, the hazard barrier, PCF sampling of the sun term,
  quality levels, focus and point light shadows, and the fly-path budget.
tags: [rendering, metal, shadows, engine]
---

# Cascaded sun shadows

The game's rules are on [the Skyrim page](../../skyrim/rendering/shadows.md).

A depth-only pre-pass draws shadow casters into a shadow map array. The scene pass samples it with
percentage-closer filtering (PCF: several depth comparisons averaged) and darkens only the direct
sun
term. This is standard cascaded shadow mapping, as described in
[LearnOpenGL CSM](https://learnopengl.com/Guest-Articles/2021/CSM) and Microsoft's "Cascaded Shadow
Maps" technique article.

## Fitting the cascades

- Split distances use the practical scheme: `lambda * log + (1 - lambda) * uniform` per split, with
  lambda 0.7. Splits increase strictly, and the last one is the far distance.
- For each slice, the eight world corners of the camera frustum slice go into light view space. The
  light looks along the sun direction with up `(0, 0, 1)`, or `(1, 0, 0)` when the sun is near
  vertical.
- The extent is a square taken from the slice's bounding sphere, so it does not change when the
  camera turns, with a one-texel border.
- The origin snaps to the texel grid, so camera motion smaller than a texel cannot make shadows
  shimmer.
- The near plane moves back toward the sun, so casters outside the slice still write depth. It moves
  back at most 12,288 units, and never past the box around the resident cells. The loaded cells are
  the only casters, so a longer reach only wastes depth precision. This clamp does not change the
  image. Any caster with no bounds turns the clamp off.

The cascade for a fragment is the first whose far bound holds its view depth. The shader repeats the
same rule. Unused cascade entries carry the last real bound. The orthographic projection is
right-handed and maps z to Metal's 0 to 1, like the perspective projection.

## The pre-pass

The shadow map is a `depth32Float` array with 3 slices, 2048 by 2048 unless the game's
`iShadowMapResolution` asks for another power of two from 512 to 16384
([graphics options](graphics-options.md)). The game sets no top size; 16384 is the
largest Metal texture, and its 3 slices take 3 GB. A new size builds a new array while the game
runs; the old one goes once the frames that use it finish. Each cascade gets one
depth-only encoder, cleared to 1. The pre-pass runs on the same command buffer before the scene
pass, in the window and offscreen alike.

Casters are opaque and alpha-test groups, static and skinned, and terrain. Water, sky, and distant
LOD never cast. Alpha-test groups keep their cutout in the shadow (sample the texture, discard),
skinned
and morphed ones included, so hair and fur cards cast a cut-out shadow.

Each cascade draws only the instances whose box meets that cascade's frustum. An instance with no
box is drawn. The survivors go in the shadow pass's own instance ring, sized cascades times the
scene's instance capacity. It cannot share the scene's ring, because the scene pass restarts its
cursor at 0 each frame. Shadow draw uniforms have their own ring too. Both grow when the scene rings
grow. Skinned casters use the same bone palette slot as the scene pass, computed once per frame.

Metal 4 does not track hazards between encoders. Without a barrier, the scene pass sometimes sampled
the shadow array before the depth writes landed: about half of all pixels changed between identical
frames, in about half of the runs. A determinism test found it. The last drawn cascade encoder
issues
`barrier(afterStages: .fragment, beforeQueueStages: .fragment, visibilityOptions: .device)`, which
covers every cascade encoder before it.

## Far cascade reuse

The first cascade is drawn every frame. A far cascade keeps the map it drew last while
all of these hold:

- every corner of its new slice of the view projects inside the old map, depth included;
- the sun has turned less than 0.25 degrees since the map was drawn;
- the map is younger than its age limit: 2 frames for the second cascade, 4 for the third.

A kept map keeps its old light transform too, so the scene samples it where it was drawn.
To keep the map useful while the camera moves, each far cascade fits a square 10% wider
on each side than its slice needs, which makes its texels 10% larger. A moving actor's far
shadow lags by up to 3 frames. A new scene, shadows turned off, a new map size, or a new
cascade count draws every cascade again.

Acne control is a raster depth bias of 2 with slope scale 3, back-face culling, and a receiver-side
bias of 0.0015 in normalized device coordinates.

## Sampling

The scene shader computes view depth as `dot(worldPos - cameraPosition, cameraForward)`, picks the
cascade, and moves the point into light clip space. A point outside 0 to 1, or past the last split,
is lit. PCF uses `depth2d_array.sample_compare` with a radius: 0 is one tap, and r gives a
(2r + 1) squared box, so radius 1 is 3 by 3. The result multiplies only the sun Lambert term.
Ambient, directional ambient, and point lights are not touched. Static meshes and terrain both use
it.

## Quality levels

| Quality | Cascades | Distance | PCF |
| --- | --- | --- | --- |
| High (default) | 3 | `fShadowDistance`, or 12,288 units (3 exterior cells) when it is 0 | 3 by 3 |
| Low | 2 | The high distance, at most 8,192 units | One tap |
| Off | 0 | | The pre-pass is skipped |

Low keeps all 3 slices allocated and draws fewer, so changing quality allocates nothing. The
shader's
padding already handles 2 cascades. The on and off switch is separate from quality, so turning
shadows
back on keeps the chosen quality.

## Focus shadows

The game's rules for focus shadows are on the Skyrim page.

OpenSky draws each map into the top-left corner of one 1,024 by 1,024 slice of a second depth
array (the same array that holds the
[rain occlusion view](../sky/precipitation.md#roof-occlusion)). Only actors draw into it,
culled on the CPU, into rings of their own.

The shader takes the darker of the cascade result and every focus map that covers the point, each
blended toward lit by its strength, with a 3 by 3 PCF and a receiver bias of 2 world units.
So an actor's own shadow, and its shadow on the
ground near it, stay sharp where the cascade is coarse. The focus views draw only while the sun
cascades draw.

## Point light shadows

### What OpenSky draws

Each frame the 4 shadow lights nearest the camera each get one layer of a depth array; the count
of 4 is OpenSky's. A layer has the shadow map resolution of the settings. The distance of a light
is measured to its sphere, so a light whose radius holds the camera counts as 0. A light casts
when its sphere touches the camera frustum and passes the game's shadow distance cut, with a LOD
factor of 1. The game's fade dims every shadow light that is not Never Fades. The views draw only
while shadows are on. OpenSky picks the kind of view by the angle as the game does.

- A spot draws one perspective view along its axis, with the game's half angle, the record's
  near clip, and the radius as the far plane. A near clip of 0 or less uses 0.01, because a
  perspective view needs a near plane above 0; that value is OpenSky's.
- A hemisphere draws one paraboloid view and an omni light two, the second into the lower half of
  the layer, by the game's
  [paraboloid map](../../skyrim/rendering/shadows.md#the-paraboloid-map). The caster shaders map
  each vertex, and the clip distance cuts what is over 1 unit behind the view's
  plane. The CPU culls with a box around the half sphere, without that unit.
- A spot takes the casters of the sun: opaque and alpha-test groups, skinned ones, and terrain. A
  hemisphere and an omni light pick theirs by
  [the game's rule](../../skyrim/rendering/shadows.md#what-casts-into-a-paraboloid-view).
  All go through the auxiliary rings, culled by each view's frustum. A billboard casts
  from no light.
- For an omni or hemisphere light the scene shader maps the receiver exactly at each pixel, reads
  one texel, and compares with [the game's bias](../../skyrim/rendering/shadows.md#the-depth-bias).
  The casters draw without a depth bias.
- For a spot the scene shader moves the receiver 2 units along its normal against acne, takes the
  depth bias off its distance along the axis, and compares one bilinear depth sample. The stored
  bias counts as world units.
- A spot's cone and a hemisphere's half apply also on a draw that receives no shadows, and also
  for a shadow light that got no views this frame. The factor scales only that light's term, on
  meshes and terrain.

The launcher's graphics page holds the "Shadows from lights" switch, and
`openskycli game debug shadows` reads how many lights drew in `shadowLights`.

## Choosing the quality

A new renderer starts at high. `openskycli game debug shadows <off|low|high>` changes the tier
until the renderer is rebuilt; nothing saves it.

## Fly-path budget

The fly-path streaming gate (`FlyPathGateRealDataTests`, `make test PLAN=Perf`) holds both the
average and the 95th percentile shadow pass time to 14 ms. That is below half of a 30 frames per
second frame (33.33 ms) with some room over measured Whiterun runs. The benchmark tour reports the
`shadows` pass per scene ([benchmark](../tools/benchmark.md)).
