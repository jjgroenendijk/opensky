---
type: Subsystem
title: Surface shading
description: How the lit static and skinned mesh shader applies normal maps, specular, glow,
  soft, rim and back light, face tints, reflections, parallax, and tint colours, and where the
  model comes from.
tags: [rendering, metal, shading, material, engine]
---

# Surface shading

The lit mesh fragment (`staticMeshFragment`) shades every static, skinned, and FaceGen mesh.
Which terms a material has comes from its NIF shader flags and texture slots
([NIF materials](../formats/nif-materials.md), "Lit-surface terms").

Reference: NifSkope's open GLSL shaders `sk_default.frag`, `sk_msn.frag`, and
`sk_multilayer.frag` (<https://github.com/niftools/nifskope>, `res/shaders`), with the flag
rules in `src/gl/glproperty.cpp`. OpenSky follows their formulas. They are an approximation
of the game, not the game's own shaders.

## Normals

The vertex layout has no tangents. The fragment builds the tangent frame from screen-space
derivatives of the world position and the texture coordinate (a cotangent frame). The
tangent follows +u and the bitangent +v, so mirrored UVs work without a sign bit.

A probe of the real install checked the NIF tangents against the UV directions. On
`malebody_1.nif` and `farmhouse01.nif` the stored "tangent" follows +v (dot product 0.93 to
1.00) and the "bitangent" follows +u (0.95 to 0.99). NifSkope maps normal-map red to the
bitangent and green to the tangent, so red follows +u and green +v, as in OpenSky.

A model-space normal map (`_msn`, SLSF1 bit 12) stores the normal in model space, not
tangent space. Its channels are x in red, z in green, and y in blue. The probe compared the
head map `malehead_msn.dds` with the head mesh normals for all 48 axis orders and signs: this
order with all signs positive scored 0.878, the next best 0.545. The vertex shader passes the
model-to-world rotation, including the blended bone rotation of a skinned mesh, so the
fragment can turn the normal into world space.

A model-space shape stores no vertex normals. Ralof's head mesh `MaleHeadNord` has 898
vertices and none. With the default up normal on every vertex, the head would light flat.
OpenSky builds smooth vertex normals from the triangles, so the shadow offset and the
lighting without the normal map have a real normal.

## Lights

Each light, the sun and up to 7 point lights, adds the terms below. A draw takes the point
lights whose sphere reaches the sphere around its instances' bounds, as the game tests them. An
OpenSky draw groups many objects, so it keeps the 7 that cover it most: smallest
(distance - bound radius) / light radius first. Each point light's colour is times its distance
fade ([lighting](../formats/lighting.md)), and its falloff is `1 - saturate(d / r)^2`.

| Term | Per light | Scaled by |
| --- | --- | --- |
| Diffuse | `colour * max(N.L, 0)` | Albedo |
| Specular | `colour * pow(max(N.H, 0), glossiness)` | Specular colour times strength, times the normal alpha or the slot 7 specular map |
| Back light | `colour * max(-N.L, 0)` | Albedo times the slot 7 back light map |
| Rim light | `colour * pow(1 - saturate(N.V), LE2) * saturate(-L.V)` | Albedo times the slot 2 light mask |
| Soft light | `colour * (f(saturate((N.L + LE1) / (1 + LE1))) - f(saturate(N.L)))`, `f(x) = x^2 (3 - 2x)` | Albedo times the slot 2 light mask |
| Hair specular | `colour * pow(sqrt(1 - (T.H)^2), glossiness)` replaces the specular row | As specular |
| Sparkle | `colour * step(0.5, sum * z * pow(R.L', w)) * saturate(N.H')`, below | Added to the specular, times the normal alpha |

LE1 and LE2 are the two lighting effect floats of the shader property. T is the strand
direction of an anisotropic hair shape, along +v of the texture (Kajiya-Kay model). A hair
soft-lighting shape caps the summed direct diffuse light at 1, because `nif.xml` says the
flag keeps hair "from going too bright under lights".

Shader types 10 and 14 store four sparkle values, such as (7.2, 150, 1.2, 1.1) on the ice
icicles. The game uses them only on a shape with both SLSF1 bit 23 `Projected_UV` and SLSF2
bit 9 `Multi_Index_Snow`, and no vanilla shape has both. The icicles are snow through SLSF2
bit 28 instead ([snow meshes](#snow-meshes)). On such a shape, with `(x, y, z, w)` the four
values:

1. The blue channel of the game's `textures\effects\projectednoise.dds` is read at the mesh
   UV times `|x|^1.3`, `|x|^1.6`, and `|x|^1.9`. Each read, at most 1, is raised to `y`, and the
   three are summed.
2. The sum times `z`, times `saturate(R . -L)^w`, is 1 at 0.5 or more and 0 below. `R` is the
   fixed view direction (0.577, 0.577, 0.577) reflected about the normal, and `L` the direction
   to the light.
3. That is times `saturate(N . H')`, with `H'` halfway between `L` and the fixed view, times the
   light colour. The sun and each point light add, and the sum is times the normal-map alpha.

A snow pixel has no such sparkle; it has the snow sparkles instead. The game's
`[Display] bToggleSparkles` turns the term off, as does the "Snow and ice sparkle" switch.

### Snow meshes

With improved snow on, a lit shape is snow when it sets SLSF2 bit 28 without bit 29 (tree
animation), or SLSF1 bit 30. A shape with an LOD flag (SLSF2 bit 1, 2, 14, or 31) is never
snow. Snow shading is the rim sheen and the sparkles of
[snow ground](../engine/terrain.md#snow-ground), and the occlusion and specular rules below.
The snow mask is the raw diffuse alpha, not times the vertex or material alpha. The shader
type plays no part: 19 cave icicles of type 14 and 9 shapes of type 0 set bit 28.

Ambient is the six-axis directional ambient (`DALC`). Under a weather it is used alone. In an
interior the single ambient colour is added while "Base ambient light" is on. Capture pairs
against the reference game give this split: outdoors the ground is about 1.5 times too bright
with the single colour, and an inn is far too dark without it.

## The game's lit surface

A clean-room read of the game's lit shader gives these terms for an opaque lit surface:

- Sun: `shadow x sun colour x saturate(N . L)`. The sun colour is the weather's sunlight colour
  times the dimmer and the image space's sunlight scale.
- Point lights: at most 7 per draw, at most 4 of them with shadows. Each adds
  `colour x shadow x saturate(N . L) x (1 - saturate(distance / radius)^2)`.
- Specular: `pow(saturate(N . H), glossiness) x normal-map alpha x specular strength x specular
  colour`.
- Directional ambient (`DALC`): the mean of the six colours, plus, for each axis, the normal's
  part on that axis times (the second colour of the pair less the first) / 2. The pairs are in
  file order: X+ then X-, Y+ then Y-, Z+ then Z-. So an up-facing normal gets the mean plus
  (Z- less Z+) / 2.
- Emissive: the colour times the emissive multiple, added.
- Result: albedo times the light sum times the vertex colour. Fog follows in its own pass
  ([weather fog](../engine/weather.md#fog)).

A point light's colour is the `LIGH` colour times its dimmer and its distance fade
([lighting](../formats/lighting.md)). Which lights reach a shape:

- A light reaches a shape when the distance from the light to the centre of the shape's world
  bound sphere, less the bound radius, is below the light radius.
- An object whose whole bound radius is under 150 is tested once. Its lights are sorted by
  (distance - bound radius) / light radius, largest first, so the light that barely reaches
  comes first, and every shape of the object takes that list.
- A larger object is tested shape by shape. Its list keeps the order in which the lights were
  made; lights are not ranked by brightness or distance.
- Shadow lights come first. Slot 0 is always the directional light: the sun outdoors, the
  cell's directional light indoors. At most 16 entries reach a draw, and the shader uses the
  first 7 point lights.
- The choice is made again when an object is queued again, because it moved or loaded, and
  when a light moves. A moved light goes to the end of the lists.

Three optional terms, each times the light colour and the attenuation:

- Soft light (SLSF2 bit 25): `(f((N . L + w) / (1 + w)) - f(saturate(N . L))) x soft map`, with
  `f(x) = x^2 (3 - 2x)` and `w` the first lighting effect. For point lights `L` is not
  normalised.
- Back light (bit 27): `saturate(-N . L) x back light map`.
- Rim light (bit 26): `pow(1 - saturate(N . V), w2) x saturate(V . -L) x rim map`, with `w2` the
  second lighting effect.

A normal surface has no wrap: a face turned away from a light gets only ambient. Indoors the
directional ambient is the six colours of the cell lighting (`XCLL`), or of the lighting
template with inherit flag `0x1`. The cell lighting's single ambient colour is not used. The
cell's directional colour (inherit flag `0x2`) is the directional light.

An image-based term exists in the shader; its scale is 0 unless a console command sets it.
A shape with the tree animation flag (`SLSF2` bit 29) has no lighting rule of its own: only
its vertex alpha is left out of the output alpha and the alpha test.
The weather's single ambient colour (`NAM0` 3) was traced only to the light objects, not into
this shader.

The emissive colour times its multiple adds to the light, scaled by the slot 2 glow map on a
glow shape. An external-emittance shape uses the colour of its
reference's `XEMI` light, or its `XEMI` region's weather colour at this hour
([effect shapes](../formats/nif-materials.md#effect-shapes)), instead. A reference without one
keeps the NIF colour. The sun terms
use the sun shadow.

### Character light

Every loaded actor takes the game's character light on all of its lit shapes: the body, the head,
the hair, and the gear it wears. No mesh asks for it; the engine turns it on when the actor's 3D
loads. It is a grey fill with two lobes, and it is not shadowed. `N` is the surface normal, `V`
the direction to the eye, both in world space (z up).

- `primary = clamp(N . V, 0, 1)` lights the faces that look at the camera.
- `secondary = clamp(N . (0, 0.164399, -0.986394), 0, 1)` lights the faces that look down, like
  light bounced up from the ground.
- `light = (0.75 primary + 0.3 secondary) × min(max(2 L, 0), 0.75)`, with `L` the scene
  luminance the eye has adapted to.

The light is added after the sun and the point lights and before the ambient light, and the sum
is multiplied by the albedo. The sun shadow darkens only the sun and the shadowed point lights,
so an actor in shade keeps its character light.

Example: an actor seen from behind, in the shade of a roof, has its back facing the camera, so
`N . V` is about 1. With `L` at 0.5, the back takes `0.75 × 0.75 = 0.56` more light than a
wooden post beside it with the same ambient light.

The "Character light" switch on the Graphics page turns it off; the game has a setting that does
the same. `state frame` shows it under `postEffects.characterLight`. OpenSky reads `L` as its own
eye adaptation luminance.

A specular surface reflects no ambient light along the view. The game's `[Display] bIBLFEnable`
reads as "image-based lighting", but it turns on an image-based lens flare, a screen effect, not
a surface term (clean-room read of `SkyrimSE.exe` 1.7.104.0, 2026-11-06). Shiny surfaces show
their surroundings only through their environment map.

## Directional materials

A static whose `STAT` `DNAM` names a `MATO` gets that material on the faces that point along
a direction, such as snow on the tops of rocks
([environment shading records](../formats/environment-shading.md#mato)). The surface override of
every placed reference of the static carries it, and every lit shape of the model takes it:
the game sets the `Projected_UV` flag on all of them, whatever the NIF says.

The game draws two kinds (clean-room read of the game's shaders and of `SkyrimSE.exe`
1.7.104.0, 2026-11-06):

- **Single pass** (`MATO` `DATA` flag set, as on every snow material). The layer is part of the
  shape's own shading. The direction is world up, not the `MATO` projection vector, and the
  textures are the game's shared `textures\effects\projecteddiffuse.dds` and
  `projectednoise.dds`; the `MATO` model is a placeholder box. The layer UV is the world
  position turned 90 degrees, `(y, -x)`. The noise repeats every noise-UV-scale units and the
  diffuse map every two of them.
- **Overlay** (flag clear, such as dirt, moss, and ice). The game draws the `MATO` model's
  texture as a second pass. Faces take it when they point against the projection vector:
  the vanilla vectors point down, such as (0, 0, -1), so the overlay lies on top. The texture
  repeats every material-UV-scale units, with a hard cut at the edge. A `MATO` whose model has
  no texture, such as the missing `ShaderTests\ShaderBox.nif`, draws no overlay. The
  texture coordinate is the world position in a frame across that direction, so a slanted
  vector, such as the moss of `TundraMossMaterialObject`, does not stretch the texture on
  steep faces. For a vector straight down it is the world `(y, -x)`, as for a single-pass
  layer. OpenSky draws the overlay inside the shape, with the same cut.

The edge, with `c = cos(DNAM max angle)` and `n` the noise texture's red channel:

```text
edge = (N . direction) * vertex alpha - ((1 - c) * falloff bias + c) - (1 - c) * falloff scale * n
```

So a face takes the layer where `N . direction > c + (1 - c) * (bias + scale * n)`.

- With the game's `[Display] bEnableProjecteUVDiffuseNormals` on, a single-pass face mixes in
  the diffuse map times the single-pass colour, by `smoothstep(-0.1, 0.1, edge)`.
- With it off, the face takes the single-pass colour, or white when the record has none, with a
  hard edge at 0.
- The game's normal maps of a single-pass layer change only the normal it keeps for
  reflections and ambient occlusion, not the lighting normal, so OpenSky does not use them.
- An overlay is lit with the base shape's normal map, at the mesh UV. Its x and y are times
  the `MATO` normal dampener, then the normal is normalized again: 0 makes it flat, 1 keeps
  it. The cut uses the full normal. OpenSky lights the overlay pixels with the dampened
  normal, but with the shape's other terms. The game lights them with only the sun, the point
  lights, and the ambient light, times the overlay texture.

A material whose last `DATA` field is set also gives the shapes the snow shading: the rim
sheen and the sparkles of [snow ground](../engine/terrain.md#snow-ground). In the install the
field is set on 34 of 42 winning records, dirt, moss, and ice included, and the game applies
it to all of them. The snow mask is:

| Case | Mask |
| --- | --- |
| Single-pass layer | The layer's blend |
| Single-pass layer on a shape with SLSF1 bit 30 | `min(1, diffuse alpha + blend)` |
| Overlay pixel, snow material | 1 |
| Overlay pixel, other material | 0 |
| No layer on the pixel, [snow mesh](#snow-meshes) | The diffuse alpha |

The game drops the shape's own specular there and adds the point lights' specular to the rim.
OpenSky does the same, by the snow mask: the sun's specular goes, and the point lights'
specular stays, without the shape's specular colour and mask.

## Albedo

The albedo starts as diffuse times vertex colour. Then, in this order:

1. Multi-layer parallax mixes in the slot 6 inner layer, seen through a refracted view ray.
   The outer layer wins where the view is grazing or the diffuse alpha is high.
2. FaceGen: the slot 3 detail map, then the slot 6 face tint, overlay-blend over the albedo,
   and the result doubles where a detail map is used. These steps run in gamma space.
3. The environment cube map adds its reflection, times the environment scale and the slot 5
   mask (or the normal alpha without a mask). With SLSF2 bit 15 (`EnvMap_Light_Fade`) it
   adds to the albedo, so the light scales it. Without the bit it adds to the lit colour.
4. A hair tint colour multiplies the albedo. A skin tint colour (shader type 5) overlays
   it in gamma space instead, the same blend as the face tint.

The skin tint is the actor's `QNAM` colour, or the NIF's own tint colour without one.
NifSkope multiplies it, but a multiply darkens the body far below the head: Ralof's
`QNAM` is (0.78, 0.69, 0.66), which multiplies the body by about 0.5 in linear space,
while the overlaid face tint brightens the head. The game shows no seam at the neck, so
OpenSky blends the body like the face. This is a match to observed output, not a
confirmed game formula.

In the game, distant terrain (type 18) multiplies the albedo by
`0.37 + 0.8333 x lerp(n, 0.37, s)`. `n` is `textures\terrain\noise.dds`, a 512 x 512 grey
texture with mean 0.215, read at the texture UV x 3. `s = 0.8 x smoothstep(0.4, 1.0,
0.55 (r + g + b))` of the albedo, so bright texels, such as snow, keep more of the fixed 0.37.
Example: a snow texel of (0.9, 0.9, 0.95) gives `s` = 0.8, and with `n` = 0.215 the factor is
`0.37 + 0.8333 x 0.339` = 0.65; a dark texel with `s` = 0 gives about 0.55. The shader takes
no vertex colour and has no shadow. Its normal map is in model space, stored x, z, y. The
light is the sun times `N . L`, the directional ambient, and up to 7 point lights.
Object LOD uses plain lit shading with no shadow. Neither has a term that shines without
light: the vanilla LOD files carry no emissive colour, and the image-based term is 0.

The Creation Kit brightens terrain LOD textures when it builds them, and the game darkens
them again in the type 18 shader with the noise texture. Object LOD textures are not
brightened. The xLODGen author (sheson) describes the same rule. OpenSky uses the game's
noise rule above on vanilla blocks. A block OpenSky generates from `LAND` has not been
brightened, so the shader first applies the Creation Kit's curve, `gain * source^1.145` in
gamma space (0 to 1), and then the noise rule. With the noise term off, the LOD texture is
drawn as stored. `openskycli game state frame` reports the curve under `terrainLOD`.

The gain differs between worldspaces, so OpenSky fits it per worldspace from that
worldspace's own files. A mod worldspace needs no entry in any table. The fit reads up to
64 level-4 LOD blocks spread over the LOD area, takes the 4 x 4 mip of each (one texel per
cell), and compares each texel with the cell's `LAND` colour. The gain is the median of
`texel / land^1.145`. With fewer than 16 cells it falls back to gain 2.431, the fit for
Tamriel. The first LOD ring of a session is built before the plugins are read, so it uses
that fallback until the ring is rebuilt.

Measured on the user's install, LOD brightness over `LAND` brightness, mean over all cells:

| Worldspace | Built from | Ratio |
| --- | --- | --- |
| Tamriel, Sovngarde, Skuldafn, Blackreach, Markarth, Japhet's Folly | `Skyrim.esm` | 1.73 to 1.86 |
| Solstheim | `Dragonborn.esm` | 1.90 |
| Forgotten Vale, Dawnguard HQ | `Dawnguard.esm` | 1.74 to 1.77, but 13 % lower than Tamriel at the same brightness |
| Soul Cairn | `Dawnguard.esm` | 1.42 |

The game has one shader and no worldspace field for this, so in the game the Dawnguard
worldspaces most likely show a slightly darker LOD ring. OpenSky fits each worldspace and
does not show that step.

Parallax (type 3) shifts the texture coordinate before any sampling:
`uv += V.xy * (height * 0.08 - 0.04)`, with V the view direction in the tangent frame.

Skyrim cube maps are DirectX cubes, Y up and left-handed. The world is Z up and
right-handed, so the lookup swaps Y and Z.

## Gamma

The game shades in gamma space. OpenSky samples sRGB textures into linear values, so a
colour that the game multiplies in gamma space must be made linear first. Vertex colours,
which hold baked ambient occlusion and the hair colour, and the hair tint colour are
raised to the power 2.2 while "Vertex colours in gamma space" is on. The terrain's `LAND`
vertex colours and the grass tint follow the same switch, and so does the base ambient
switch for terrain, grass, and decals. Without that, a vertex
colour of 0.5 darkens a surface to 0.5 of its linear value instead of about 0.22, and baked
shading looks washed out and grey.

The light colours are gamma values too: the weather's sunlight, ambient, and `DALC`, the
cell lighting, and each light's colour. The game adds the lights in gamma space and
multiplies the gamma albedo by the sum. OpenSky does the same sum, then raises it to the
power 2.2 before it multiplies the linear albedo. For a product, that gives exactly the
game's colour. A mesh with specular light does the whole sum in gamma space and makes the
result linear at the end. Fog mixes in gamma space, with the gamma fog colour. The sky,
cloud, sun, and moon colours are made linear before they are drawn.

A capture pair on 2026-11-06 showed why: OpenSky's sky at noon was (121, 170, 193) where the
game's was (53, 99, 116), which is the game's colour encoded as sRGB a second time.

## Output clamp

After fog, the game's lighting shader multiplies the colour by a fixed scene scale of 1/1.2 and
clamps each channel to at most 1 (behaviour described from a clean-room read of the game's
shaders in `Skyrim - Shaders.bsa` and of `SkyrimSE.exe` 1.7.104.0, 2026-11-06). The scale does
not depend on the hour, the weather, or the image space. The sky takes the same scale with its
sky scale ([light scales](image-space.md#bloom-and-light-scales)). The clamp comes
before any frame-wide step, so a surface brighter than 1 after lighting cannot get brighter on
screen. OpenSky does both for lit meshes and terrain. The scale applies to the gamma value, so
in linear terms it is `(1/1.2)^2.2`. Water takes the scale and the clamp too, and grass the
clamp after its own scale. Effect shapes and the sky are not clamped.

## Grass

Grass has its own light, simpler than the lit meshes (clean-room read of the game's shaders and
of `SkyrimSE.exe` 1.7.104.0, 2026-11-06, behaviour only):

- Every blade faces up: the light uses the instance's up axis, not the mesh normal.
- Light = sun colour x `NdotL` x shadow + the single ambient colour. The sun colour does not
  take the image space sunlight scale. A shadowed blade keeps 30 % of the sun.
- The result times the texture, the vertex colour, and the instance brightness is scaled by
  1/1.2, or by 1 when both fog distances are 0. The grass shader itself has no fog, no clamp,
  and no point light. It writes the same targets as the deferred lit shapes, so the screen
  fog and the final clamp most likely apply to grass later.
- The instance brightness is one grey value: `0.31 R + 0.37 G + 0.32 B` of the land vertex
  colour under the blade, times `(1 - range) + range x u`, with `u` random in [-0.25, 0.25)
  and `range` the `GRAS` colour range. It is clamped to [0, 0.99].

Trees take the lit mesh path. OpenSky applies the frame fog and then the clamp at 1 to grass.

## Refraction

A refraction shape, such as the heat haze over a fire, shows the scene behind it. After the
blended shapes, the scene pass ends, its colour is copied, and a second encoder draws each
refraction shape as that copy, sampled at an offset. The water pass splits the same way for
its depth copy. The offset is the slot 0 normal map's red and green, times the refraction
strength, times a tenth of the screen, times the vertex and material alpha. A fire
refraction shape scrolls the normal map half a texture per second. The reach and the scroll
rate are OpenSky choices: the game's formula is not documented. A refraction shape casts no
sun shadow.

## Settings

The launcher's Graphics page has one switch per term group under "Surface shading". The
switches write the `rendering.shading.*` player settings. A frame applies them as a mask over
each material's terms, so turning a term off costs no rebuild. Two switches act on effect shapes
and particles instead: "Soft effect edges" and "Scene light on effects"
([effect shapes](../formats/nif-materials.md#effect-shapes)). "Glow and emissive colour" also
switches the external emittance of effects.

## Not modelled

- Parallax occlusion (type 7). No vanilla shape uses it, and its tail is skipped.
