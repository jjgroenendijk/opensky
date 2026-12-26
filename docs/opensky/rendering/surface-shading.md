---
type: Subsystem
title: Surface shading
description: How the lit static and skinned mesh shader applies normal maps, specular, glow, soft,
  rim and back light, face tints, reflections, parallax, and tint colours, and where the model
  comes from.
tags: [rendering, metal, shading, material, engine]
---

# Surface shading

The game's rules are on [the Skyrim page](../../skyrim/rendering/surface-shading.md).

The lit mesh fragment (`staticMeshFragment`) shades every static, skinned, and FaceGen mesh.
Which terms a material has comes from its NIF shader flags and texture slots
([NIF materials](nif-materials.md), "Lit-surface terms").

Reference: NifSkope's open GLSL shaders `sk_default.frag`, `sk_msn.frag`, and
`sk_multilayer.frag` (<https://github.com/niftools/nifskope>, `res/shaders`), with the flag
rules in `src/gl/glproperty.cpp`. OpenSky follows their formulas.

## Normals

The vertex layout has no tangents. The fragment builds the tangent frame from screen-space
derivatives of the world position and the texture coordinate. Both axes have length 1 and are square
to the vertex normal. The sign of the UV area on screen makes them follow +u and +v on a mirrored UV
and on a back face too. `openskycli nif` prints how the stored vectors of a shape lie against its u
and v. The
vertex shader passes the model-to-world rotation, including the blended bone rotation of a skinned
mesh, so the fragment can turn a model-space normal into world space. OpenSky builds smooth vertex
normals from the triangles for a model-space shape, so the shadow offset and the lighting without
the normal map have a real normal.

## Lights

Each light, the sun and up to 7 point lights, adds the terms below. A draw takes the point
lights whose sphere reaches the sphere around its instances' bounds, as the game tests them. Each
point light's colour is times its distance
fade ([lighting](lighting.md)), and its falloff is `1 - saturate(d / r)^2`.

| Term | Per light | Scaled by |
| --- | --- | --- |
| Diffuse | `colour * max(N.L, 0)` | Albedo |
| Specular | `colour * pow(max(N.H, 0), glossiness)` | Specular colour times strength, times the normal alpha or the red of the slot 7 specular map |
| Back light | `colour * max(-N.L, 0)` | Albedo times the slot 7 back light map |
| Rim light | `colour * pow(1 - saturate(N.V), LE2) * saturate(-L.V)` | Albedo times the slot 2 light mask |
| Soft light | `colour * (f(saturate((N.L + LE1) / (1 + LE1))) - f(saturate(N.L)))`, `f(x) = x^2 (3 - 2x)` | Albedo times the slot 2 light mask |
| Hair specular | `colour * pow(sqrt(1 - (T.H)^2), glossiness)` replaces the specular row | As specular |
| Sparkle | `colour * step(0.5, sum * z * pow(R.L', w)) * saturate(N.H')`, below | Added to the specular, times the normal alpha |

LE1 and LE2 are the two lighting effect floats of the shader property. T is the strand
direction of an anisotropic hair shape, along +v of the texture (Kajiya-Kay model). A hair
soft-lighting shape caps the summed direct diffuse light at 1, because `nif.xml` says the
flag keeps hair "from going too bright under lights".
The "Snow and ice sparkle" switch turns the sparkle term off too.

Ambient is the six-axis directional ambient (`DALC`). Under a weather it is used alone. In an
interior the single ambient colour is added while "Base ambient light" is on. Capture pairs
against the reference game give this split: outdoors the ground is about 1.5 times too bright
with the single colour, and an inn is far too dark without it.

## Directional materials

For an overlay OpenSky reads the saved lighting shader property as it reads the one of a shape. The
texture set comes from the property's own stream, so no mesh is loaded. A stream it cannot read
counts as no saved property, and the static draws as it is.

When a model loads, each shape that takes the overlay gets a second mesh with the saved look and the
shape's own normal map. It draws with the depth bias of a decal, so it wins over the shape at the
same depth. The shader drops the pixels past the edge. The normal map is read at the mesh UV, and
every other map across the overlay's direction. A second mesh casts no shadow, because the shape
does.

A single-pass layer is drawn inside the shape. OpenSky does the same as the game for the
specular of a snow shape, by the snow mask: the sun's specular goes, and the point lights' specular
becomes a grey of the [snow ground](../world/terrain.md#snow-ground), without the shape's specular
colour and mask.

## Albedo

The albedo starts as the diffuse map. A face or skin shape takes its
[tint](../../skyrim/rendering/surface-shading.md#faces-skin-and-hair) first, then the vertex colour
multiplies. The tint formulas need the values stored in the files. The sampler decodes sRGB, so the
shader encodes each sample again, blends, and decodes the result. A tinted face then goes on like
a plain shape whose diffuse map holds the blended values.

A face without a detail map uses the constant 64 in the shader. A face without a tint binds the
grey 128 placeholder. The renderer loads the face tint of a baked head by the path of the NPC, as
the game does.

A hair shape uses the hair factor in place of its vertex colour. Then, in this order:

1. Multi-layer parallax mixes in the slot 6 inner layer, seen through a refracted view ray.
   The outer layer wins where the view is grazing or the diffuse alpha is high.
2. The environment cube map adds its reflection, times the environment scale and the slot 5
   mask (or the normal alpha without a mask). With SLSF2 bit 15 (`EnvMap_Light_Fade`) it
   adds to the albedo, so the light scales it. Without the bit it adds to the lit colour.

Distant terrain and object LOD shade by their own rules ([LOD shading](lod-shading.md)).

Parallax (type 3) shifts the texture coordinate before any sampling:
`uv += V.xy * (height * 0.08 - 0.04)`, with V the view direction in
[model space](../../skyrim/rendering/surface-shading.md#parallax).

Skyrim cube maps are DirectX cubes, Y up and left-handed. The world is Z up and
right-handed, so the lookup swaps Y and Z.

## Gamma

OpenSky samples colour textures as sRGB into linear values. The soft and rim light mask, the back
light map, the glow map, and the specular map scale the light sum, which is in gamma space, so they
are loaded without a conversion. A
colour that the game multiplies in gamma space must be made linear first. Vertex colours,
which hold baked ambient occlusion and the hair colour, and the hair tint colour are
raised to the power 2.2 while "Vertex colours in gamma space" is on. The terrain's `LAND`
vertex colours and the grass tint follow the same switch, and so does the base ambient
switch for terrain, grass, and decals. Without that, a vertex
colour of 0.5 darkens a surface to 0.5 of its linear value instead of about 0.22, and baked
shading looks washed out and grey.
OpenSky does the same sum as the game, then raises it to the power 2.2 before it multiplies the
linear albedo. For a product, that gives exactly the game's colour. A mesh with specular light does
the whole sum in gamma space and makes the result linear at the end. Fog mixes in gamma space, with
the gamma fog colour. The sky, cloud, sun, and moon colours are made linear before they are drawn.

A capture pair on 2026-11-06 showed why: OpenSky's sky at noon was (121, 170, 193) where the
game's was (53, 99, 116), which is the game's colour encoded as sRGB a second time.

## Output clamp

OpenSky does both for lit meshes and terrain. The scale applies to the gamma value, so in linear
terms it is `(1/1.2)^2.2`. Water takes the scale and the clamp too, and grass the clamp after its
own scale. Effect shapes and the sky are not clamped.

## Grass

OpenSky applies the frame fog and then the clamp at 1 to grass.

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
([effect shapes](nif-materials.md#effect-shapes)). "Glow and emissive colour" also
switches the external emittance of effects.

## Commands

- `openskycli game state frame` shows the character light switch under `postEffects.characterLight`.
