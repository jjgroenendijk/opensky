---
type: File Format
title: Effect shader records
description: Skyrim SE EFSH effect shaders and the five DATA sizes.
tags: [format, plugin, magic, rendering]
---

# Effect shader records

`EFSH` gives a magic effect its look on an actor: a membrane, an edge glow, and particles.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## Fields

| Field | Type | Meaning |
| --- | --- | --- |
| `ICON` | zstring | Fill texture |
| `ICO2` | zstring | Particle texture |
| `NAM7` | zstring | Holes texture |
| `NAM8` | zstring | Membrane palette texture |
| `NAM9` | zstring | Particle palette texture |
| `DATA` | 308 to 400 bytes | The shader settings |

## DATA

`DATA` is a list of 100 members of 4 bytes each, in the order of xEdit's
`wbRecord(EFSH, ...)`. Older form versions stop early. The install has five sizes: 308,
312, 344, 396 and 400 bytes. OpenSky reads members until the bytes end and keeps the
size.

Most members are floats. These are not:

| Member | Storage |
| --- | --- |
| Legacy flags (first) | uint8 and 3 unused bytes |
| Blend modes, z-tests, animated-frame members | uint32 |
| Fill, edge, color-key and edge-width colors | RGBA bytes |
| Add-on models, ambient sound | FormID |
| Texture count U and V, flags | uint32 |
| Scene-graph emit depth limit (last) | uint16 and 2 unused bytes |

Flags:

| Bit | Meaning |
| --- | --- |
| 0x01 | No membrane shader |
| 0x02 | Membrane palette colour |
| 0x04 | Membrane palette alpha |
| 0x08 | No particle shader |
| 0x10 | Edge colour inverse: the edge colour becomes (c − 255) / 255 |
| 0x20 | Skin only: the membrane goes only on geometry whose shader has the FaceGen detail map or FaceGen tint flag, that is skin and face |
| 0x40 | Ignore texture alpha |
| 0x80 | Projected UVs |
| 0x100 | Ignore base geometry alpha |
| 0x200 | Effect lighting |
| 0x8000 | Animated particles |
| 0x10000 | Particle palette colour |
| 0x20000 | Particle palette alpha |
| 0x01000000 | Blood geometry: on a weapon enchantment the shader covers the weapon's blood geometry instead of the whole model |

A palette flag with no palette texture uses a default grey texture. The vanilla records set
0x1 60 times, 0x2 113, 0x4 100, 0x8 49, 0x10 17, 0x20 once, 0x40 36, 0x80 37, 0x100 27,
0x200 once, 0x400 19, 0x8000 32, 0x10000 84, and 0x20000 83. A size that is not a multiple of 4
is tallied.

These flags are the word near the end of `DATA`, member 96 of 100. Vanilla `EnchArmorFireFXS`
holds 0x3000E: both palettes on the membrane and both on its particles.

For a record of form version below 26, the game changes the word W it read:

1. Bits 0 to 7 of W become the legacy flags byte, the first `DATA` byte.
2. Bit 0x8000 is set when W's original bit 0x1 was set, and cleared when not.
3. Bit 0x10000 follows W's original bit 0x2 the same way.
4. Bit 0x20000 follows W's original bit 0x4 the same way.
5. All other bits of W stay.

At form version 26 or above, W is used as it is. Example: version 25, legacy byte 0x4E, and W
0x01038005 give 0x0102804E. Bits 0x1 and 0x4 of W set 0x8000 and 0x20000, and bit 0x2 is clear,
so 0x10000 is cleared. Vanilla `EnchFireFXShader` holds 0x4E in both places. OpenSky treats a
`DATA` too short to hold W as W = 0.

### Weapon enchantment target

A weapon enchantment's shader starts when the weapon is drawn, only when the weapon is
enchanted and has enough charge for one use.

- Without the blood geometry flag, the shader goes on the weapon node's first child: the
  weapon's own model, not a shield or a quiver the actor also wears.
- With the flag, every shape whose shader is a decal and not No_Fade is made visible, and decal
  shapes get a blood fade of 0. When the weapon node has children, the game then searches depth
  first, starting with the node itself, for the first shape whose shader has Decal or
  Weapon_Blood. The shader goes on that shape only. With no such shape, or a node with no
  children, it goes on the weapon node.

No `Skyrim.esm` `EFSH` sets the flag. OpenSky marks each held weapon model and keeps each
shape's place in its model, which is the depth-first order.

## How the game draws a membrane

The membrane draws over the actor's own meshes, with the mesh's texture coordinates. Its size is
twice the radius of the node it is on.

- Fill texture (`ICON`): each frame the UV offset grows by the frame time times the fill scroll
  speed U and V. The fill UV is the mesh UV times the fill texture scale U and V, plus the offset.
  Textures wrap.
- Edge term: e = (1 − saturate(N · V)) to the power of the edge falloff. N is the surface's own
  normal map at the unscaled mesh UV, and V points to the eye.
- Without a palette, colour = (fill texture rgb + fill colour) × (fill texture alpha × fill
  alpha) + e² × edge alpha × edge colour, and alpha = fill texture alpha × fill alpha + e × edge
  alpha.
- With a palette (`NAM8`), the base alpha is a0 = fill alpha + e × edge alpha. Palette alpha
  (flag 0x4) samples the palette at u = fill texture alpha, v = a0. Palette colour (flag 0x2)
  samples it at u = fill texture green and v = the red of the current fill colour, then
  multiplies by the fill colour scale. The edge colour is not used.
- Without palette colour, the fill colour is multiplied by the fill colour scale.
- Pixels below the alpha-test reference (see holes) are thrown away. Fog is blended in, then the
  colour is multiplied by one value per draw.
- Decal geometry never gets the membrane.

Fill colour: the effect's age is clamped to the key 1 to key 3 times. The colour is a straight
blend between the two keys around it (RGB only), so after the key 3 time it holds key 3. The
fill colour scale keys blend the same way.

Alpha curves, for fill and edge alike, step each frame:

- rise by (frame time / fade-in time) × full ratio, up to the full ratio;
- hold for the full time;
- fall by |full − persistent| × (frame time / fade-out time), down to the persistent ratio.

If the fade-in and full times are both 0, the curve starts at the full ratio. When the effect
finishes after its fade-in and full times, alpha falls at max(persistent / fade-out, 0.05) per
second down to 0; with a persistent ratio of 0 the full ratio stands in for it, and a fade-out
time of 0 drops it to 0 at once. The pulse multiplies: alpha × (1 + amplitude × sin(2π ×
frequency × age)), clamped to 0 to 1. Both curves are also multiplied by the actor's own fade.

Holes (`NAM7`): the alpha-test reference, 0 to 255, is a straight blend from the holes start
value to the end value between the start and end times, clamped; with equal times it is the
start value. With a holes texture, the game adds a depth-only pass of the target's own meshes and
moves their normal lit passes to a later group. The depth pass samples the holes texture at the
mesh UV, with the mesh material's own UV offset and scale; the fill scroll and fill scale are not
used. It keeps a pixel only where the texture's green channel is at least reference / 255, so the
surface dissolves where green is below the reference. Skinned meshes follow the same rule. The
membrane uses the same reference for its own alpha test. Example: with a holes start of 0, an end
of 255, and times 0 to 2 s, at 1 s the reference is 127.5, so every pixel whose green is below 0.5
is gone.

Blending: the source and destination blend members 1 to 11 are Zero, One, SrcColor,
InvSrcColor, SrcAlpha, InvSrcAlpha, DestAlpha, InvDestAlpha, DestColor, InvDestColor, and
SrcAlphaSat; 0 is Zero. The membrane blend operation is not read. The membrane z-test member maps
0, 1, 4, 5, 6, and 7 to the default less-or-equal test, 2 and 3 to two other modes, and 8 to a
fourth; vanilla uses 3 (242 records) and 7 (38). The particle blend operation and z-test are not
read. Particles use the same blend table, always blend, and get no alpha test.

OpenSky draws every membrane with additive blending and one depth test, and does not read the
blend or z-test members. A fill or palette texture that does not load draws as white. Membrane
particles draw with the blend table: the source and destination pairs (5, 2), (2, 2), and (9, 1)
give additive, additive-one, and multiply blending, and any other pair gives alpha blending. The
holes texture cuts membranes on the player and on actors, up to four holes textures a frame.

## How the game emits particles

With flag 0x8 clear, the actor emits particles (`ICO2`):

- An effect on one target gets `ceil(max(full particle birth ratio, persistent count) / 78)`
  emitters, each a block of 78 particles that emits over the whole geometry or skeleton of the
  target. There is no emitter per bone or per mesh.
- The particle alpha curve, the same shape as the fill curve, gives a share of the target count.
  The live target per emitter is that share × 78 × a global density, at most 78 per emitter,
  spread over the emitters in order: the live target count is cut into chunks of 78.
- The global density is 1. Each frame the game counts the live particles of every effect shader
  and of one other particle system. When the count is above the particle budget setting, 750 by
  default, the density is `(750 / count)^2`. Example: 1000 live particles give a density of
  0.5625.
- New particles per frame = |frame time| / lifetime × target; the fraction carries to the next
  frame.
- Birth position = a picked point + its normal × (offset + (random − 0.5) × offset variance). On
  a plain mesh the point is a random vertex of a random piece of geometry, not weighted by area,
  with its vertex normal, or its normalised position when it has none. On a skinned mesh it is a
  random point on a random bone segment, with a random direction at right angles to the bone.
  Hidden geometry is skipped.
- The particle uses its lifetime and variance, the speed and acceleration along the normal, the
  speed variance, initial velocity 1 to 3 and acceleration 1 to 3, the rotation and rotation
  speed with their variances, the texture count U and V, and the explosion wind.
- Colour keys 1 to 3 (RGB and alpha) blend over their times; the colour scale is multiplied by
  0.8333. Scale keys 1 and 2 blend over their times.
- Animated particles (0x8000): frames per life = frame count + random(frame count variance);
  the start frame = start + random × start variance. Each frame the frame grows by frames per
  life / lifetime × frame time; past the end frame it wraps to the loop start plus a random
  share. The cell is (frame mod count U, frame / count U).
- Made once per particle slot, and kept for every rebirth: a life rate f, random in
  1 ± lifetime variance / lifetime; a start angle, rotation ± its variance, in degrees; a spin,
  rotation speed ± its variance, in degrees per second; a speed factor k, random in
  1 ± speed variance / speed, or 1 for a speed of 0; and a texture cell in the U and V counts.
- A particle dies when age × f reaches the lifetime. With t = age × f and s = t / lifetime, its
  position is birth + t × (normal × speed × k + initial velocity 1 to 3 + the direction from the
  wind point × explosion wind speed) + 0.5 × t² × (normal × acceleration + acceleration 1 to 3).
  The wind point is in the emitter's space, 0 in vanilla.
- Size over s: from 0 up to scale key 1 at key time 1, then to key 2 at key time 2, then down to
  0 at s = 1. The key times are shares of the life. The size value is the half-size of the
  square. It is added in clip space before the perspective divide, scaled by `(1 / K,
  aspect / K)` with `K = tan(camera FOV / 2) × 1.3032254` (`1 / tan(37.5°)`). So the square
  shrinks with distance like an object, and its size does not depend on the field of view: a
  half-size of about 0.767 × the scale value in game units, a full width of about 1.53 × scale.
- The square faces the camera and turns in screen space by start angle + spin × age.
- Colour over s: key 1 rises from alpha 0 by time 1, blends to key 2 and key 3, then fades to
  alpha 0 from time 3 to s = 1. Alpha is then multiplied by the particle material's alpha,
  normally 1. The particle alpha curve only sets the live count, and the fill and edge curves do
  not touch particles.
- The pixel colour is rgb × 0.8333 × colour scale. Palette colour samples at (texture green,
  vertex red), palette alpha at (texture alpha, vertex alpha). With no palette the colour is
  texture × vertex colour. UV = (cell + corner) / count.
- The source and destination blend members are used. The blend operation and z-test are not.
  Particles are depth tested and write no depth.

Addon models fade in and out with the addon fade times and scale members.
