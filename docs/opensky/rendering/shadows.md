---
type: Subsystem
title: Cascaded sun shadows
description: The depth-only cascade pre-pass - cascade fitting and texel snapping, per-cascade
  caster culling, the hazard barrier, the soft edge, quality levels, focus and point light
  shadows, and the fly-path budget.
tags: [rendering, metal, shadows, engine]
---

# Cascaded sun shadows

The game's rules are on [the Skyrim page](../../skyrim/rendering/shadows.md).

A depth-only pre-pass draws shadow casters into a shadow map array. The scene pass compares each
receiver with it and darkens only the direct sun term. This is standard cascaded shadow mapping, as
described in [LearnOpenGL CSM](https://learnopengl.com/Guest-Articles/2021/CSM) and Microsoft's
"Cascaded Shadow Maps" technique article.

## Fitting the cascades

- The slices, their overlap, and the bias follow
  [the game's rules](../../skyrim/rendering/shadows.md#the-slices).
- The light looks along the sun direction with up `(0, 0, 1)`, or `(1, 0, 0)` when the sun is near
  vertical.
- The view is a square with the diameter of the slice's bounding sphere, so its size does not change
  when the camera turns. The radius is worked out in camera space, where no rounding error of a far
  world position reaches it.
- The square's corner moves in whole texels of a grid that is fixed in the world, so a moving camera
  does not make shadow edges shimmer.
- Each cascade has two transforms. The one the map is drawn with has near and far planes around the
  slice. The other starts 15000 units behind the camera and picks the casters. A caster in front of
  the drawn near plane lands on it, because the encoder clamps depth instead of clipping.

The cascade for a fragment is the first whose far bound holds its view depth; in the overlap the
shader blends it with the next. The orthographic projection is right-handed and maps z to Metal's 0
to 1, like the perspective projection.

## The pre-pass

The shadow map is a `depth32Float` array with 2 slices, 2048 by 2048 unless the game's
`iShadowMapResolution` asks for another power of two from 512 to 16384
([graphics options](graphics-options.md)). The game sets no top size; 16384 is the
largest Metal texture, and its 2 slices take 2 GB. A new size builds a new array while the game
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
- the map is younger than 2 frames.

A kept map keeps its old light transform and bias too, so the scene samples it where it was drawn.
To keep the map useful while the camera moves, each far cascade fits a square 10% wider
on each side than its slice needs, which makes its texels 10% larger. The bias
keeps its length in units. A moving actor's far
shadow lags by up to 1 frame. A new scene, shadows turned off, a new map size, or a new
cascade count draws every cascade again.

## Sampling

The scene shader follows [the game's test](../../skyrim/rendering/shadows.md#the-test). A point
outside the map is lit. The sampler blends the comparisons of 4 texels, and the shader takes the
mean of 16 such points. Where the 16 points sit in their square is OpenSky's own choice: a sequence
that spreads them evenly. Lamps and focus shadows use the same points. The result multiplies only the
direct sun term.

The sunbeam march reads one point per step.

## Quality levels

| Quality | Distance | Sun test |
| --- | --- | --- |
| High (default) | Outdoors `fShadowDistance`, or 8000 when it is 0; 3000 in an interior | 16 points |
| Low | The high distance, at most 3000 | One point |
| Off | | The pre-pass is skipped |

The on and off switch is separate from quality, so turning shadows back on keeps the chosen quality.

## Focus shadows

The game's rules for focus shadows are on the Skyrim page.

OpenSky draws each map into the top-left corner of one 1,024 by 1,024 slice of a second depth
array (the same array that holds the
[rain occlusion view](../sky/precipitation.md#roof-occlusion)). Only the map's own actor draws into
it, culled on the CPU, into rings of their own.

Each drawn mesh instance carries the number of its actor's map, or 0. The shader reads that one map,
so nobody else's skin and no ground reads it. The focus views draw only while the sun cascades draw.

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
- For an omni or hemisphere light the scene shader maps the receiver exactly at each pixel, takes
  the 16 points around it, and compares with
  [the game's bias](../../skyrim/rendering/shadows.md#the-depth-bias).
- For a spot the shader compares the receiver's perspective depth at the same 16 points.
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
