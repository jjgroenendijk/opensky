---
type: Game Behaviour
title: Surface shading
description: How the game lights and shades a surface: tangent and model-space normals, sparkles
  and snow meshes, the lit surface terms, character light, directional materials, gamma, the
  output clamp, and grass.
tags: [rendering, shading, material]
---

# Surface shading

## Normals

The stored NIF "tangent" follows +v and the "bitangent" follows +u. Each channel of a normal map
becomes `value x 2 - 1`. Red multiplies the bitangent, green the tangent, and blue the normal, and
the sum is brought to length 1. So red above 0.5 tilts the normal towards growing u, and green above
0.5 towards growing v, down the image. Nothing is negated, on a mirrored UV and on a back face too.

Example: the pixel (0.75, 0.5, 1) gives (0.5, 0, 1), so the normal is (0.447, 0, 0.894) along u, v,
and the vertex normal.

A model-space normal map (`_msn`, SLSF1 bit 12) stores the normal in model space, not
tangent space. Its channels are x in red, z in green, and y in blue.

A model-space shape stores no vertex normals. Ralof's head mesh `MaleHeadNord` has 898
vertices and none. With the default up normal on every vertex, the head would light flat.

## Lights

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
A snow pixel has no such sparkle; it has the snow sparkles instead. The game's `[Display]
bToggleSparkles` turns the term off.

### Snow meshes

With improved snow on, a lit shape is snow when it sets SLSF2 bit 28 without bit 29 (tree
animation), or SLSF1 bit 30 ("base object is snow"); tree animation does not block bit 30. A
shape with an LOD flag (SLSF2 bit 1, 2, 14, or 31) is never snow. With projected UV (a snow
directional material) bit 30 also gives the projected snow shading, and the share is
`min(alpha + s, 1)` where the coverage `s` is above 0, else 0, so such a mesh sparkles only
where it is covered. A multi-index snow shape (type 14) drawn as snow has a share of 1. Snow
shading is the rim sheen and the sparkles of [snow ground](../world/terrain.md#snow-ground),
and the occlusion and specular rules below.
The snow mask is the raw diffuse alpha, not times the vertex or material alpha. The shader
type plays no part: 19 cave icicles of type 14 and 9 shapes of type 0 set bit 28.

## The game's lit surface

The game's lit shader uses these terms for an opaque lit surface:

- Sun: `shadow x sun colour x saturate(N . L)`. The sun colour is the weather's sunlight colour
  times the dimmer and the image space's sunlight scale.
- Point lights: at most 7 per draw, at most 4 of them with shadows. Each adds
  `colour x shadow x saturate(N . L) x (1 - saturate(distance / radius)^2)`.
- Specular: `pow(saturate(N . H), glossiness) x normal-map alpha x specular strength x specular
  colour`. It [fades with the distance](object-fade.md#highlight-and-reflection) of the object,
  and so does the environment map. A glossiness of 0 or less counts as 1. A shape with SLSF2 bit
  21 uses the [anisotropic highlight](#anisotropic-highlight) instead.
- Directional ambient (`DALC`): the mean of the six colours, plus, for each axis, the normal's
  part on that axis times (the second colour of the pair less the first) / 2. The pairs are in
  file order: X+ then X-, Y+ then Y-, Z+ then Z-. So an up-facing normal gets the mean plus
  (Z- less Z+) / 2.
- Emissive: the colour times the emissive multiple, added.
- Result: `C`, the albedo times the light sum times the vertex colour. The game limits it to
  `C1 = min(C, C - F / 1.2 + 1)`, with `F` the colour `C` after fog, and only then adds the
  specular light. The sum gets the same limit. Both start where the pixel is full white after the
  [output scale](#output-clamp), so neither changes what is seen. Fog follows in its own pass
  ([weather fog](../sky/weather.md#fog)).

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

- Soft light (SLSF2 bit 25):
  `saturate(f(saturate((N . L + w) / (1 + w))) - f(saturate(N . L))) x soft map`, with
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
([effect shapes](effect-shapes.md)), instead. A reference without one
keeps the NIF colour. The sun terms
use the sun shadow.

The game reads every map of this sum as the value stored in the file. A soft map texel of 128
scales the soft light by 0.5.

### Faces, skin, and hair

Which shapes these are is under [skin and face
tints](../formats/nif-materials.md#skin-and-face-tints). Faces and skin differ from other lit
shapes only in the base colour. All values are stored values from 0 to 1, per channel: `d` the
diffuse map, `t` the face tint, `m` the detail map, and `c` the skin colour.

- **Face**: `(d^2 + 2 d t (1 - d)) x factor`. The factor is `(m + 1/255) x 255/64` for red and
  blue, and `m x 255/64` for green.
- **Skin**: `(d^2 + 2 d c (1 - d)) x (259/256, 255/256, 259/256)`.

Nothing clamps the result. The vertex colour and the light sum multiply it afterwards. A tint of
0.5 leaves `d` as it is, and a detail texel of 64 leaves the brightness almost as it is.

| `d`, `t` or `c`, `m` | Blend | Face green | Face red and blue | Skin green | Skin red and blue |
| --- | --- | --- | --- | --- | --- |
| 0.5, 0.5, 0.25 | 0.5000 | 0.4980 | 0.5059 | 0.4980 | 0.5059 |
| 0.3, 0.2, 0.25 | 0.1740 | 0.1733 | 0.1760 | 0.1733 | 0.1760 |
| 0.7, 0.8, 0.3 | 0.8260 | 0.9873 | 1.0002 | 0.8228 | 0.8357 |

A face always has both steps. Without a face tint the game uses a flat 128, and without a detail
map a flat 64. Without a diffuse map it uses (128, 128, 255).

**Hair**: the diffuse map times `1 + g (h - 1)`, with `h` the hair colour and `g` the green of
the vertex colour. The rest of the vertex colour does not multiply hair. Example: `g` 0.5 and a
hair colour channel of 0.4 give the factor 0.7, and `g` 0 leaves the hair texture as it is. SLSF1
bit 18 (`Hair_Soft_Lighting`) selects this rule and the tinted highlight below. It does not soften
or limit the light.

### Anisotropic highlight

A shape with SLSF2 bit 21 (`Anisotropic_Lighting`), such as hair, takes this highlight from the sun
and from each point light:

- `N` is the normal with the normal map, `Nv` the vertex normal, and `T` the direction of the
  normal map's red channel (+u). `L`, `V`, and `H` are the directions to the light and to the eye,
  and the half vector, in world space with z up.
- `A = normalize(0.5 N + Nv)` and `B = normalize(A - 0.05 T)`.
- `lobe(X) = (1 - min(|X . L - X . H|, 1))^glossiness`. The dot products are not clamped.
- Each light adds `(lobe(B) x tint + 0.7 lobe(A)) x max(L.z, 0) x light colour x shadow`, with
  `tint` the hair factor above. A shape that is not hair has only the `0.7 lobe(A)` part.
- The sum takes the normal-map alpha, the specular strength, and the specular colour, as every
  highlight does. The diffuse map does not multiply it.

So a light overhead gives the full highlight and a light at the horizon gives none. Hair turned away
from a light can still shine, because nothing tests `N . L`.

Example: `N` = `Nv` = (0, -0.55, 0.835), `T` = (1, 0, 0), `V` = (0, -1, 0), `L` = (0.48, -0.36,
0.8), glossiness 70, alpha 0.5, strength 1.82, specular colour (0.875, 0.941, 0.957), hair colour
(0.635, 0.604, 0.447), green 1, and sun colour (1, 0.95, 0.9). The lobes are 0.591 for `A` and
0.871 for `B`, and the highlight is (0.616, 0.612, 0.504).

### Parallax

`V` is the direction from the surface to the eye.

- Plain parallax (type 3) adds `(V.x, V.y) x (height x 0.08 - 0.04)` to the UV. `V` is in the space
  of the model here, not along u and v. Example: a height of 1 and a `V` of (0.6, 0, 0.8) add
  (0.024, 0).
- A multi-layer shape (type 11) takes `v`, the parts of `V` along u, v, and the normal. `n` is the
  normal map's value, mixed from (0, 0, 1) by the refraction scale and not brought back to length 1.
  With `r = 2 (v . n) n - v`, the inner layer is read at `uv x inner scale + r.xy x thickness x a /
  (1024 x |r.z|)`, where `a` is the inner layer's alpha at the UV before the shift. Example: with a
  flat normal map, `v` = (0.6, 0, 0.8), a thickness of 10, and `a` = 1, u moves by -0.0073.

### Back faces

The normal is never flipped: a back face takes the light of the front. Back faces draw only with
SLSF2 bit 4.

### Character light

Every loaded actor takes the game's character light on all of its lit shapes: the body, the head,
the hair, and the gear it wears. No mesh asks for it; the game turns it on when the actor's 3D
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
The game has a setting that turns the character light off.

A specular surface reflects no ambient light along the view. The game's `[Display] bIBLFEnable`
reads as "image-based lighting", but it turns on an image-based lens flare, a screen effect, not
a surface term. Shiny surfaces show
their surroundings only through their environment map.

## Directional materials

A static whose `STAT` `DNAM` names a `MATO` gets that material on the faces that point along
a direction, such as snow on the tops of rocks
([environment shading records](../formats/environment-shading.md#mato)). The surface override of
every placed reference of the static carries it, and every lit shape of the model takes it:
the game sets the `Projected_UV` flag on all of them, whatever the NIF says.

The game draws two kinds:

- **Single pass** (`MATO` `DATA` flag set, as on every snow material). The layer is part of the
  shape's own shading. The direction is world up, not the `MATO` projection vector, and the
  textures are the game's shared `textures\effects\projecteddiffuse.dds` and
  `projectednoise.dds`; `MATO` `DNAM` plays no part. The layer UV is the world
  position turned 90 degrees, `(y, -x)`. The noise repeats every noise-UV-scale units and the
  diffuse map every two of them.
- **Overlay** (flag clear, such as dirt, moss, and ice). The game draws a second pass with a copy
  of the last lighting shader property in the `MATO` `DNAM` fields: its textures, shader flags,
  colours, and values. The `MATO` model is never loaded. The second pass keeps the base mesh's
  normal map, its vertex colour switch, and its light data. The falloff, the UV scales, and the
  normal dampener of `DATA` are applied after that.
  Faces take it when they point against the projection vector:
  the vanilla vectors point down, such as (0, 0, -1), so the overlay lies on top. The texture
  repeats every material-UV-scale units, with a hard cut at the edge. A `MATO` with no lighting
  shader property in `DNAM` shows no overlay, and the base mesh draws as usual. The overlay
  is lit as the saved property's own shader type, so a saved glow map and emissive colour show.
  An empty or missing diffuse texture draws the flat normal colour, (128, 128, 255). A shape
  that is blended, alpha tested, or already a decal takes no overlay. The
  texture coordinate is the world position in a frame across that direction, so a slanted
  vector, such as the moss of `TundraMossMaterialObject`, does not stretch the texture on
  steep faces. For a vector straight down it is the world `(y, -x)`, as for a single-pass
  layer.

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
  reflections and ambient occlusion, not the lighting normal.

- An overlay is lit with the base shape's normal map, at the mesh UV. Its x and y are times
  the `MATO` normal dampener, then the normal is normalized again: 0 makes it flat, 1 keeps
  it. The cut uses the full normal. The game lights them with only the sun, the point
  lights, and the ambient light, times the overlay texture.

A material whose last `DATA` field is set also gives the shapes the snow shading: the rim
sheen and the sparkles of [snow ground](../world/terrain.md#snow-ground). In the install the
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

## Gamma

The game shades in gamma space. The light colours are gamma values too: the weather's sunlight,
ambient, and `DALC`, the cell lighting, and each light's colour. The game adds the lights in gamma
space and multiplies the gamma albedo by the sum.

## Output clamp

After fog, the game's lighting shader multiplies the colour by a fixed scene scale of 1/1.2 and
clamps each channel to at most 1. The scale is 1 while the game draws its menus, so an item in a
menu does not take it. It does not depend on the hour, the weather, or the image space. The sky
takes the same scale with its sky scale ([light scales](image-space.md#bloom-and-light-scales)).
[Effect shapes](effect-shapes.md#the-colour) take the scale but not the clamp.
The clamp comes before any frame-wide step, so a surface brighter than 1 after lighting cannot get
brighter on screen.

## Grass

Grass has its own light, simpler than the lit meshes:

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
Trees take the lit mesh path.
