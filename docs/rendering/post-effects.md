---
type: Subsystem
title: Screen-space post effects
description: The effects the image-space composite draws from the scene colour and depth -
  FXAA, ambient occlusion, indirect light, screen-space reflection, volumetric light, depth of
  field, and lens flare - which game option turns each one on, and its values.
tags: [rendering, image-space, metal]
---

# Screen-space post effects

The [image space pass](image-space.md) also draws the game's screen-space effects.
Each one is a game option on the launcher's graphics page
([graphics options](../engine/graphics-options.md)). They all read pixels around the one they
change, and most read the scene depth. So when any of them is on, the composite uses its split
path: the scene pass ends, the colour and the depth are copied, and one fullscreen triangle
reads both copies. The grade (tone mapping, tint, fade) runs after the effects, in the same
shader.

The shader rebuilds a pixel's world position from its depth with the inverse of the frame's
view-projection matrix. Upscaled frames add a sub-pixel jitter, which this matrix leaves out.
A frame with no perspective projection, or in a render debug view, draws no effect.

## FXAA

`[Display] bFXAAEnabled`. FXAA (fast approximate anti-aliasing) smooths stair-step edges. It
runs first, on the colour the other effects start from.

- The brightness of a pixel is the square root of its linear luminance.
- Where the pixel and its 4 diagonal neighbours differ by less than 0.0312, or less than 1/8
  of the brightest, the pixel stays as it is.
- Otherwise the neighbours give the edge direction. Two taps at 1/6 of the step average to a
  near result, and two more at 1/2 widen it. The wide result wins unless its brightness
  leaves the neighbours' range.

With an upscaler on, FXAA runs on the smaller scene image, before the upscaler.

## Ambient occlusion

`[Display] bSAOEnable`. Ambient occlusion darkens creases and corners, where less light from
the sky reaches.

- The surface normal comes from the depth of the four neighbours. Each axis takes the shorter
  of its two steps, so an edge does not bend the normal. A compute pass writes it once a frame
  for this trace and the indirect light trace.
- It runs in three compute passes after the scene copy: a trace, then a blur along each screen
  axis. The composite reads the blurred result.
- 5 taps sit on a spiral around the pixel, out to the game's radius of 250 world units, at
  the game's angles `(i + 0.5) × 2.512` radians. A per-pixel noise angle turns them, and the
  turn moves by the golden ratio each frame, so the blend over time averages several turns.
  The game also takes 5 taps and turns them each frame.
- Each tap adds the game's term `max(R² - |v|², 0)³ × max((v . N - b) / (|v|² + 0.01), 0)`,
  where `v` is the vector to the tap in world units and `N` the normal. The bias `b` is
  `2.5 + 2 × (x² + y²) + 10 × max(d / 7000 - 0.3, 0)`, with `x` and `y` the pixel's place in
  clip space and `d` its camera distance. So the bias grows toward the screen edge and far
  away.
- The game's contrast curve: `A = max(1 - sum × 15 / R⁶, 0)`, then `ao = A^0.22`, from the
  game's contrast value 0.11 (`A^(2 × 0.11)`). The sky is not changed.
- Blend over time: the trace keeps each pixel's occlusion and camera distance. Next frame it
  finds the same world point in that history through last frame's view, and
  `ao = ao + w × (history - ao)`. The weight is the game's two ramps multiplied:
  `max(1 - 200 × |Δd| / 7000, 0)` for the distance change, and
  `clamp(1 - 0.3 × |Δao|, 0, 1)` for the occlusion change. So a steady pixel keeps its
  history, and a change fades it out. After a resize or a frame without occlusion, the new
  value stands alone.
- Blur: the game's 7 taps at 0, ±2, ±4, and ±6 texels, with weights 0.153, 0.445, 0.423, and
  0.393, first along x, then along y. A tap whose camera distance differs from the pixel's by
  5 percent or more counts for nothing, so the blur does not cross an edge.
- It multiplies the whole lit colour by `ao`: the sun, point lights such as torches, the
  ambient light, and glow alike. The game does the same: its scene colour holds all the
  light in one target, and the occlusion step multiplies that colour (clean-room read of the
  game's shaders in `Skyrim - Shaders.bsa`, 2026-11-06, behaviour only). The game keeps
  the snow mask in its own target. A switch, on by default, turns occlusion off where the mask
  is above zero; whether the occlusion shader then also raises `ao` by a bias on snow is not
  confirmed. OpenSky leaves a pixel with snow unchanged
  ([snow ground](../engine/terrain.md#snow-ground)).
- It darkens the colour under the fog, as the game's fog variant does. The fog part of the
  pixel, `fog colour × fog amount`, stays as it is, and only the rest is multiplied by `ao`.
- The effect fades out between 2,048 and 4,096 units from the camera. Far away, depth
  precision makes the normals noisy, and the noise would darken the whole distant view.

## Indirect light

"Screen-space indirect light" on the launcher, off by default as in the game. Lit surfaces
bounce some of their colour onto the surfaces that face them. The game traces it at full size,
blends it with last frame, blurs it, and adds it to the scene colour before tone mapping.

```mermaid
flowchart TD
    A[Trace: 15 taps per pixel] --> B[Blend with last frame's unblurred trace]
    B --> C[Fade out by distance]
    C --> D[Keep as next frame's history]
    C --> E[Blur: 15 taps across, then 15 down]
    E --> F[Composite: scene colour + light]
```

All lengths are game units, and `z` is the pixel's linear view depth. The defaults are a
strength `s` of 50, a radius `R` of 100, and a base bias of 2.5. A half-size option exists and
is off by default.

The trace:

- Tap `i`, 0 to 14, sits `(100 R / z) × (i + 0.5) / 15` pixels from the pixel, at the angle
  `(i + 0.5) × 3.349334 + φ_pixel + φ_frame` radians. The 100 is fixed: it does not follow the
  field of view or the screen size. Nothing caps the spread.
- `φ_pixel = 10 × ((3 px) XOR ((px + 1) py))`, in wrapping 32-bit integers with `px` and `py`
  the pixel's column and row, then read as radians. It does not change between frames.
- `φ_frame` is a new random angle from 0 to π each frame. Only pixels with `z` up to 3500 add it.
- A tap reads its depth from a depth pyramid at level `clamp(floor(log2 h) - 3, 0, 4)`, with
  `h` its distance in pixels, and rebuilds its position from the pixel it lands in.
- `v` runs from the pixel to the tap. The pixel's normal `N` comes from the normal buffer; the
  tap's normal `N_t` comes from the 2 x 2 derivatives of the tap positions. A tap adds its
  scene colour times
  `max(((v . N)(v . N_t) - b) / (|v|⁴ + 0.01), 0) × max(R² - |v|², 0)³ × (1 - |v| / R)`.
  There is no minus sign before either dot product.
- The bias is `b = 2.5 + 5 × (x² + y²) + 10 × max(min(z / 7000, 1) - 0.3, 0)`, with `x` and `y`
  the pixel's place on the screen from -1 to 1.
- The light is `max(sum / R⁶ × s / 3, 0)`. Nothing else clamps a tap, the sum, or the light.

Because `(v . N)(v . N_t)` is at most `|v|²`, a tap nearer than about 1.6 units is rejected, and
one tap's `((v . N)(v . N_t) - b) / |v|⁴` is at most `1 / (4b)`, 0.1 at the centre bias. So at
the default strength one tap adds at most `0.1 × 50 / 3`, about 1.7 times its colour, and the
blur spreads it.

The blend with last frame: `out = cur + w × (history - cur)`, with
`w = 0.3 × max(1 - 200 × |dn - dn_last|, 0) × Σ max(1 - 0.7 × |Δc|, 0)` over the three colour
channels and `dn = min(z / 7000, 1)`. `w` is 0 when last frame's point is within 1 percent of the
screen edge. The result is then faded by the smoothstep of `(10000 - z) / 10000`. That faded,
unblurred value, with `dn`, is next frame's history.

The blur is the engine's plain separable blur: 15 taps at -7 to +7 pixels across, then 15 down,
with no depth test. The composite adds the blurred light to the scene colour; it does not
multiply it by the albedo or the occlusion. The sky gets no light because the distance fade is 0
there.

OpenSky follows this rule at full size, with these differences:

- It turns the tap normal around, so a surface facing back at the pixel counts. The game's tap
  normal comes from the derivatives of taps that each pixel turns differently, so it is noise.
  A clean normal with the game's sign would reject nearly every facing tap.
- Its normals come from the depth, because it has no normal buffer. Pyramid level `L` holds the
  depth of the top-left pixel of each `2^L` square, a point sample, and a tap rebuilds its
  position, normal, and colour from that pixel.
- The blur weights are a Gaussian of deviation 7 / 3; the game's table is not known.
- The per-frame turn comes from a hash of the frame counter.

A tap past the radius, or one whose `|v . N| × |v|` cannot pass the bias, has weight 0, so the
trace skips its normal and its colour. `state frame` shows the switch under
`postEffects.indirectLight`.

## Volumetric light

`[Display] bVolumetricLightingEnable` and `iVolumetricLightingQuality`. Sun light that falls
through the air between the camera and a surface makes shafts where shadows break it. By
default the game draws none in interiors.

Each weather names 4 `VOLI` volumetric lighting records in `WTHR` `HNAM`, one per time of
day ([UESP VOLI](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/VOLI)). They blend with
the same time-of-day and weather-transition weights as the sky colours. An interior, or a
weather without the link, uses the fallback values in brackets below. Each field maps to the
shader like this:

| `VOLI` field | Use | Fallback |
| --- | --- | --- |
| `CNAM` intensity | scales the summed light | 2 |
| `DNAM` custom colour contribution `c` | light = sun colour × (1 - c) + colour × c | 0 |
| `ENAM` to `GNAM` colour | as above | 1, 1, 1 |
| `HNAM` density contribution `d` | density = 1 + d × (noise - 1) | 0 |
| `INAM` density size | one noise cell is 64 × size units | 10 |
| `JNAM` wind speed | the noise drifts 4 × speed units per second along X | 0 |
| `KNAM` falling speed | the noise falls 64 × speed units per second | 0 |
| `LNAM` phase contribution `p` | phase = 1 + p × (Henyey-Greenstein - 1) | 1 |
| `MNAM` phase scattering `g` | the Henyey-Greenstein asymmetry | 0.6 |
| `NNAM` sampling range factor `r` | the slices are even in `depth ^ r` | 40 |

The vanilla records all use colour 1, 1, 1, custom colour 0, density 0.3, size 10, wind 15,
falling 0.3, and range 40. Intensity runs 1 to 4, and `p` and `g` run 0.7 to 0.85.

The sum follows the Windows game, observed in the reference game:

- The air between the near plane and the far plane is cut into slices. The slices are even
  in `depth ^ r`, where depth is the 0 to 1 depth buffer value. With `r` = 40 almost all
  slices lie far away, so the light shows as bright haze on distant land and on the sky.
- Each slice adds `lit × density × phase`. `lit` is one tap of the
  [sun cascades](shadows.md), and 1 past the last cascade. The phase is
  `(1 - g²) / (4π (1 - g cos))` with the angle between the view ray and the sun.
- A pixel takes the slices in front of it; the sky takes them all. The result is
  `intensity × sum / slice count`, times the light colour. It is added to the scene colour
  after the fog and before the luminance measure, the bloom, and the tone curve, so the
  eye adaptation sees it.
- OpenSky fills the game's grid for the quality ([sizes](image-space-chain.md#volumetric-light))
  in one dispatch: a thread per column samples each slice and writes the running sum. The
  sample moves through 8 steps of the slice, one per frame. A full-size pass reads the grid
  at the pixel's share of the slices, the sky the whole column, and blends it with last
  frame's at the same world point, 0.75 to last frame. The occlusion's depth-aware blur
  follows, across and then down.
- With shadows off, every slice counts as lit.

## Depth of field

`[ImageSpace] bDoDepthOfField`. The current image space's `DNAM` gives a strength, a focus
distance, a range, and a code for the sides, the sky, and the blur radius
([image space records](../formats/image-spaces.md#depth-of-field)). Weather and cell image
spaces blend the strength, distance, and range by weight. The code does not blend that way:
its low 3 bits (sides and sky) and its bits from 7 up are ORed over every image space in the
blend, whatever its weight. Its radius part, from bit 3 up, is a weighted sum cut to a whole
number after each add, so the radius can drop during a transition. The strongest running
modifier with a depth of field strength above 0 replaces all four values, with no blend
([image space records](../formats/image-spaces.md#imad-header)). A use-target modifier with
no target, as the console, Papyrus, and magic effects start them, uses a distance of 0 and a
range of 1, so every pixel past 1 unit gets the whole strength.

### The game's blur

The game makes one blurred copy of the frame and mixes it with the sharp frame. Each pixel's
blur amount, 0 to 1, sets the mix.

```mermaid
flowchart TD
    A[Scene colour] --> B[4 x 4 box downsample to a quarter of the size]
    B --> C[Depth-aware 5-tap Gaussian across, then down]
    A --> E[mix sharp and blurred by the amount]
    C --> E
    D[Scene depth] --> F[Blur amount per pixel]
    F --> E
    E --> G[Composite]
```

- The amount ramps from 0 at the focus distance to 1 at the focus distance plus the range on
  the far side, or minus the range on the near side. The range is the width of the ramp, not
  a distance from the camera. The amount is then multiplied by the strength, which is not
  clamped.
- The code picks the sides: far only, near only, both, or neither. When `code & 3` is 2 (far
  only), the "distant" composite runs: `amount = saturate((z - distance) / range)`. Otherwise
  the normal composite runs: near blur when `code & 3` is below 2, far blur when bit 0 is
  clear. Every vanilla image space code is `2 + 4n`, so the distant composite always runs and
  an image space alone never blurs the foreground. Near blur comes only from a modifier's front
  flag or from the focus on the view centre.
- The pixel's amount is `saturate(ramp) x strength x (1 - 0.5 x sky share)`, with no other
  scale. The depth of field runs while the game option is on, its internal switch is on (the
  default), and the blended strength is above 0, or the camera is under water and the under-water
  image space has a strength above 0. Fully under water, that image space's four values replace
  the others. With the vanilla under-water values (distance -50, range 500, far only),
  everything past about 450 units is the blurred copy. After the blur, the same pass lays the
  under-water fog over the pixel ([water](water.md#under-the-water)). When the camera is half
  under water, a screen mask keeps the under-water blur and fog below the water line. A depth
  of 0.00001 or less never blurs.
- A modifier's code is its `DNAM` flags byte, read the same way.
- Example: strength 0.7, distance 0, and range 10,000, as in the fog image spaces. A tree
  2,500 units away gets 0.7 x 0.25 = 0.175, so its pixels are 17.5 percent the blurred copy.
  A mountain past 10,000 units gets 0.7.

The blurred copy:

- The 4 x 4 box makes a quarter-size image: 480 x 270 for a 1920 x 1080 frame. All the blur
  steps count in its texels, so the blur scales with the screen size.
- The usual path, picked by an INI switch that is on by default, is a depth-aware compute blur
  at quarter size, across and then down. It shares its launcher with the volumetric light blur, but
  it is its own shader: the volumetric light blurs one channel with its own kernel. It ignores
  the blur radius in the code. Its kernel is a 5-tap Gaussian; the weights from the
  centre out are 0.38774, 0.24477, and 0.06136. The reach is about 8 full-size pixels, plus the
  box.
- The Gaussian is depth-aware. In each pass, `s` is 4 times the centre's raw hardware depth
  minus that of the taps at ±1 and ±2, and `w = min(|s| x 25, 1)`. The result moves
  back toward the unblurred centre by `0.5 x smoothstep(w)`, so a depth step keeps at most
  half its sharpness.
- The other path runs when that switch is off, or when the compute blur fails. It uses the
  radius `r = (code >> 3) & 15` from the code, 0 meaning 3 and at most 7: a separable
  Gaussian of `2r + 1` taps, one quarter-size texel apart. The reach is `4r` full-size pixels,
  plus the box. Its weights, from the centre out:

| `r` | Weights |
| --- | --- |
| 1 | 0.787, 0.1065 |
| 2 | 0.4026, 0.2442, 0.05449 |
| 3 | 0.2707, 0.2167, 0.1113, 0.03663 |
| 4 | 0.2042, 0.1802, 0.1238, 0.06628, 0.02763 |
| 5 | 0.164, 0.1514, 0.1191, 0.07981, 0.04559, 0.02219 |
| 6 | 0.137, 0.1297, 0.1097, 0.08311, 0.05633, 0.03417, 0.01854 |
| 7 | 0.1177, 0.113, 0.09997, 0.08151, 0.06125, 0.04242, 0.02708, 0.01593 |

The copy is blurred from the whole frame, with no mask for sharp pixels. So a sharp shape in
front of a blurred background spreads a halo into the background around it; the depth-aware
step halves that halo at most. The background never covers the sharp shape, because the
shape's own amount is near 0.

### What the depth holds

The effect reads the frame's hardware depth as it is when the image space steps run, not the
linear camera-Z target. That depth holds
the nearest of:

- opaque shapes and terrain;
- the kept texels of alpha-tested shapes: tree leaves and branches, grass, and decals;
- object LOD and tree LOD;
- the first-person arms and weapon, in their own depth range of 0 to 0.01;
- distant LOD terrain, and the sky at the far value.

Alpha-blended shapes test depth and never write it, and most vanilla effects and particles do
not write it either. So a see-through surface takes the blur of what is behind it. A shape
whose NIF clears the depth write flag never reaches this depth.

- A depth up to 0.01 is first-person: it is stretched by 100 and turned into a distance with the
  first-person camera's near and far planes. A larger depth `d` becomes `d' = 1.01 d - 0.01` and
  then `z = n f / (f - d' (f - n))` with the world camera's near and far planes. The arms are near,
  so a far-side blur reaches them only when the focus distance is near 0.
- A depth above 0.999999 is sky. Without the sky flag, the sky gets the full far blur. With
  it, a sky pixel reads 9 depths on a 3 x 3 grid, 3 pixels apart. With 9 sky depths it stays
  sharp. Otherwise it uses the average depth, and its amount is multiplied by
  `1 - 0.5 x` the sky share, so the horizon gets about half the blur.
- Water, alpha-blended shapes, particles, the sun glare, and the first-person colour draw
  before the effect and blur with the scene. The screen blood and the whole interface draw
  after it and never blur.

### Focus on the view centre

Bit 7 (0x80) of the frame's final depth of field code focuses on what the view centre shows.
The code is the winning modifier's `DNAM` byte 225, or the image space's own code when no modifier
has a strength above 0 ([image space records](../formats/image-spaces.md#depth-of-field)). No
vanilla image space code sets the bit. A modifier's "Use Target" (byte 224) only sets the
distance and range from its target. With the bit on, dynamic INI values replace the strength,
distance, and range, and the menu's depth of field blur slider scales the strength:

- The focus `f` is the camera distance at the screen centre, mixed with 8 points on a ring
  around it. Sky and far points count as 50,000 units.
- `t = clamp((f - 100) / 900, 0, 1)`. The range grows from 100 to 10,000 units and the
  strength falls from 0.8 to 0.56 as `t` goes from 0 to 1: each is a mix of a near-focus
  value and a far-focus value by `t`. The blur grows over the range on both sides of `f`,
  unless the modifier's flags pick a side; the side choice still applies with this focus.
- The centre counts 0.6 as much as each ring point while the view moves. Once the view has
  turned less than 2 degrees and moved less than 5 units for 0.5 seconds, its weight eases to
  1.6 outdoors, or 1.0 indoors, over 1 second on a quarter sine. A turn or move resets it.

The game finds the focus on the GPU with a centre weight; the ring of 8 points at 5 percent of
the screen from the centre is OpenSky's. `state frame` shows `usesTarget`, `focusesCentre`, and
the `centreWeight` under `postEffects.depthOfField`.

## Screen-space reflections

The game's screen-space reflection option turns on the reflection of lit surfaces, as well as
the water's own reflection ([water](water.md)). Each opaque lit pixel stores its reflection
mask in the scene alpha as `1 + mask`; snow stores OpenSky's own value, below 0.5. A half-size
compute pass traces each pixel with a mask, as
[the game's trace](game-screen-effects.md#screen-space-reflections) says, and blends with
last frame. The composite then adds `min(max(rgb × 0.64, 0), 0.4 × scene)`. `state frame`
reports the switch under `postEffects` as `reflections`.

## Lens flare

The sun's lens flare comes only from the weather's lens flare link, `WTHR` `GNAM`. No vanilla
weather has one, so the vanilla sun shows no flare, no ghost discs, and no halo.

## Image-based lens flare

`[Display] bIBLFEnable`. Bright parts of the frame bleed into soft streaks along the screen
axes. [Game screen effects](game-screen-effects.md#image-based-lens-flare) has the game's
steps and values. OpenSky runs the same steps in compute passes on the scene copy, and the
composite adds the result after the volumetric light.

The game works on its stored colour values. OpenSky's scene colour is linear, so the first
step turns it into gamma values, and the composite adds the flare in gamma values too. Only
a colour above 1 passes the threshold. Lit surfaces are clamped to 1
([output clamp](surface-shading.md#output-clamp)), so the streaks come from effects such as
flames and from the sky. `state frame` reports the switch as `imageFlare`.

## Where OpenSky differs

- Ambient occlusion: the tap reach on screen comes from the projection, because the game's
  screen units are not known. The game's history weight also drops where an object moves
  against the camera motion; OpenSky reprojects with the camera only, so it has no such term.
  The 5 percent edge of the blur is OpenSky's own. The camera distance stands in for the
  game's linear depth.
- Screen-space reflections: the ray starts from the normal rebuilt from the depth, not
  from the normal map. The reflection is added to the colour after the fog, because
  OpenSky fogs each surface as it draws it.
- Depth of field: OpenSky mixes with the game's blurred copy, made by the usual 5-tap path.
  The ramp ends at the range as a distance from the camera, not at the distance plus the
  range, and the strength is clamped to 0 to 1.
- The volumetric light's noise scales from `VOLI` fields to world units are OpenSky's
  reading of the field names. The noise drifts along X, because no wind direction is known.

## The game's occlusion steps

Behaviour described from a clean-room read of the game's shaders and of `SkyrimSE.exe`
1.7.104.0 on 2026-11-06. Which user value feeds which shader value is likely, not confirmed.

- Defaults: on, intensity 15, radius 250 game units, bias 2.5, a contrast exponent of 0.11,
  and a history difference factor of 0.3.
- Each tap adds `max((v . N - b) / (|v|² + 0.01), 0) × max(R² - |v|², 0)³`, where `v` is the
  view-space vector to the tap in game units. A tap counts only if its stored depth is not in
  front of a threshold.
- The bias `b` grows with depth and toward the screen edge:
  `b = bias + 10 × max(depth / 7000 - 0.3, 0) + 2 × (x² + y²)`, with `x` and `y` in clip space.
- The 5 taps sit at angle `(i + 0.5) × 2.512` radians plus a per-pixel angle, which changes
  each frame for near pixels. Tap `i` reaches `0.2 × (i + 0.5) × R / depth` on screen.
- Contrast: `A = max(1 - sum × intensity, 0)`, then `A' = A^(2k)` for a contrast value
  `k` below 0.5, else `A' = A^(1 / (2 - 2k))`. With the default 0.11, `A' = A^0.22`.
- Blend over time: `out = A' + w × (history - A')`, with `w = m × a × z`. The motion term
  `m = max(1 - 200 × |motion change|, 0.2)` compares the motion with the motion a little
  ahead along it. The value term is `a = clamp(1 - 0.3 × |A' - history|, 0, 1)`, and the
  depth term is `z = max(1 - 200 × |depth / 7000 - history depth|, 0)`. There is no hard
  cut. Sky pixels output 1.
- Blur: a 7-tap two-pass blur at 0, ±2, ±4, and ±6 texels, with weights 0.153, 0.445, 0.423,
  and 0.393, each cut by the depth difference.
