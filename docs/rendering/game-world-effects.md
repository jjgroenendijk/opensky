---
type: Subsystem
title: Game world effects
description: How the game draws rain and snow, region emittance, reference fades and mesh
  detail levels, particle spin and inherited velocity, and lightning bolts, and how it marks
  a location cleared, as a behaviour reference for OpenSky.
tags: [rendering, weather, particles, reference, clean-room]
---

# Game world effects

This page describes game behaviour that OpenSky does not match yet. It is a reference for
building it.

Source: a clean-room read of `SkyrimSE.exe` 1.7.104.0 and the compiled shaders in
`Skyrim - Shaders.bsa`, 2026-11-06. The page holds behaviour only: no code, no names from the
binary, and no setting names. The marks [confirmed], [likely], and [not found] mean the same as
on [game screen effects](game-screen-effects.md).

## Rain and snow

OpenSky draws a hand-tuned particle volume around the camera. The game draws a fixed grid of
quads that scrolls [confirmed].

### Record data

The `SPGD` data floats, in order: fall speed, spin speed (degrees per second), size X, size Y,
centre offset minimum and maximum, starting spin range (degrees), subtexture columns and rows,
type (0 rain, 1 snow), box size (4096 by default), and density (0 counts as 1). The texture is
the record's `ICON` path. With no path, a soft smoke texture is used
([environment shading](../formats/environment-shading.md)).

### Geometry

It is built once [confirmed]:

- 1000 particles on a 10 x 10 x 10 grid in the box. The cell size is box / 9. Each particle
  is moved by up to half a cell at random. Edge cells wrap into the box.
- Each particle is a quad with corners at (+-size X, +-size Y), turned by a random angle in
  the spin range.
- The centre offset is `u x (maximum - minimum)` along the turned x axis. The minimum
  [likely] is not added.
- Each quad draws one random subtexture cell.
- There are 10 layers. Each has its own random offset of up to one box on each axis.

### Each frame

- Wind = 500 x the sky's wind speed, along the sky's wind direction, when the sky allows wind.
  Velocity = wind + the fall speed downwards [confirmed].
- The scroll offset moves by velocity x time and wraps by the box size. The spin angle moves
  by the spin speed and wraps at a full turn [confirmed].
- The box centre sits half a box ahead of the camera, along the view [likely].
- A rain streak runs from `p - velocity / 15` to `p`. Snow is a quad that faces the camera,
  scaled by the projection. Rain corners are added in clip space, unscaled [confirmed].

### Density and colour

- A weather draws `ceil(density)` layers, at most 10. Layer `i` has alpha
  `saturate(density - i)` [confirmed].
- Pixel: `rgb = texture rgb x 1/1.2`, `alpha = texture alpha x layer alpha` [confirmed].
- During a weather change with progress `t`, the new weather's density is
  `(t - begin) / (1 - begin) x density` once `t` passes `begin`. The old weather's density is
  `(1 - t / (end + 0.001)) x density`. `begin` and `end` are the weather's fade-in and fade-out
  bytes / 255 [confirmed].
- Roofs hide the rain through an occlusion view. It looks along the fall direction, the
  normalised velocity, so slanted rain stops at a roof edge. With no velocity it looks straight
  down [confirmed].
- The view is orthographic. Its width and height are the box size `S`, its near plane is at 1
  and its far plane at `4 S` [confirmed].
- Its eye is at the camera position, plus `S / 2` along the camera's forward, minus `2 S` along
  the fall direction. The eye is then rounded down to steps of `S / 128` on each of the view's
  own three axes, so roof edges do not shimmer [confirmed]. Its texel count was [not found];
  the step is 4 texels if the map is 512 wide.
- It is drawn every frame while the setting is on and the current or the last weather has rain
  or snow [confirmed]. The Low preset turns it off [confirmed].

## Region emittance

- Only shapes whose lit shader has the external emittance flag take it [confirmed].
- Their emissive colour is a live link to a colour source [confirmed]:
  - a `LIGH`: the light's colour.
  - a `REGN`: the region's colour, [likely] its map colour `RCLR`.
  - a static with the sky-static flag: the current weather's sky-statics colour (weather
    colour 13), which changes with the weather and the hour.
- The shader colour is that colour times the shape's emissive multiple. No other multiplier
  applies [confirmed]. Region and light colours have no hour or storm logic [likely].

## Reference fades

A placed reference fades out past its fade distance and back in when it comes closer.

### Distances

With `r` the bound radius (half the bounding box size if the radius is below 0.001) and `g`
the number of loaded grid cells along one side, 5 by default [confirmed]:

- `end = 4096 x g x 0.5 - (2048 + r)`: the distance to the edge of the loaded grid, less the
  radius. It is capped at `10 x r`.
- A reference with the flag that keeps it loaded in the distance uses a game setting of 10 in
  place of `g`, and has no cap.
- `start = 0.6 x end`. If `start < 500`, then `start = 500` and `end = max(1000, end)`.
- A sky-cell reference ends at 150,000 units.

### Each frame

- `d = distance from the camera to the bound centre x camera factor / type multiplier`
  [confirmed].
- The camera factor is the camera's field of view in degrees / 80. The 80 is fixed; it is not
  the player's field-of-view setting. So a wider view fades nearer, and a zoom fades farther
  [confirmed].
- Type multipliers: objects 5, items 3, actors 6, sky cell 1. A multiplier of 0 or less never
  fades. The presets set objects / actors / items to 5 / 5 / 1.5 (Low), 7 / 7 / 3 (Medium),
  9 / 9 / 6 (High), and 30 / 15 / 10 (Ultra) [confirmed].
- A second set of multipliers per cell kind (complex scenes, cities, interiors) is chosen each
  frame, but nothing reads it. It does not reach the fade [confirmed].
- Target: 1 when `d <= start`, else `1 - (d - start) / (end - start)` [confirmed].

```mermaid
stateDiagram-v2
    [*] --> Hidden
    Hidden --> FadingIn: target above 0.7
    FadingIn --> Visible: after 1.2 s
    Visible --> FadingOut: target below 0.3
    FadingOut --> Hidden: after 2 s
    FadingIn --> FadingOut: target below 0.3
    FadingOut --> FadingIn: target above 0.7
```

- One frame moves the alpha by at most 0.1 [confirmed].
- A timed step runs only for a reference that was also updated on the frame before.
  Otherwise the fade jumps to its end state [confirmed].
- The snap rule: a reference with a bound radius below 600 whose last update is more than 20
  frames old takes its state at once. It is visible when the target is above 0.7, or when it
  was visible and the target is above 0.3. Otherwise it is hidden. So a reference past its end
  distance does not show after a load [confirmed]. The frame count runs once per unpaused
  main-loop pass.

Example: a barrel with a radius of 50 has `end = min(8192 - 50, 500) = 500`, so `start = 500`
and `end = 1000`. As an item with multiplier 3 and a field of view of 80, it starts to fade
out at `3 x (500 + 0.7 x 500) = 2550` units, and back in at `3 x 650 = 1950` units.

## Mesh detail levels

- Only shapes with mesh detail levels switch [confirmed].
- There are three levels. Past the far distance the shape draws its far level. At or inside
  the near distance it draws its near level. Between the two it draws the middle level
  [confirmed].
- Trees use a far distance of 2844 and a near distance of 2048. Every other shape uses the
  two mesh detail settings: by default 9,999,999 each, so they never switch. The presets set
  far / near to 4000 / 1600 (Low), 6000 / 3000 (Medium), and 999,999 / 999,999 (High and Ultra)
  [confirmed].
- A distance above 0 is never below the shadow distance: 8000 outdoors and 3000 indoors by
  default, and by preset 3000 (Low and Medium), 8000 (High), and 10,000 (Ultra) [confirmed].
  With the default shadow distance both tree distances become 8000, so a tree has no middle
  band [likely].
- `scale = 1.2 ^ log2(radius / 256)` multiplies both distances for shapes with one flag set.
  Other shapes use 1 [confirmed]. Which shapes get the flag was [not found].
- A level change cross-fades over 1 s: the shape first fades down to 0, changes its level, and
  fades back up to 1. A change over two levels goes one level at a time. The level is chosen
  again only when no cross-fade runs [confirmed].
- A shape not updated for 20 frames takes its new level at once [confirmed].

## Particle spin and inherited velocity

These are the NIF particle modifiers ([particles](particles.md)).

- Spin on a new particle: a random axis is uniform on the sphere (`z = cos(theta)`, `theta` in
  [0, pi), and a random turn around `z`). The angle and the speed each get a uniform +-
  variation. With the two-way flag, the speed flips sign with 50 % chance [confirmed].
- Spin each update: `angle += max(dt, 0) x speed`. Above 10 pi the angle resets to 0;
  otherwise it wraps by 2 pi. Negative angles do not wrap [confirmed].
- Inherited velocity: the target node's velocity is its change in position over the last
  update. A new particle adds it with the modifier's chance in percent, times a multiplier
  drawn from `[max(m - m v, 0), m + m v]` [confirmed].

## Lightning bolts

- A bolt of generation `g` has `2^g` segments [confirmed].
- `length = 0.5^g x L + 0.25^g x U(-1, 1) x L variation`, split evenly over the segments
  [confirmed].
- `width = child width multiplier^g x width x 0.5` [likely].
- The midpoint displacement uses the arc offset x `0.5^g`. A branch starts at the midpoint of
  a random segment of its parent [confirmed].
- `V` runs from 0 to 1 along the bolt. With a fade flag, vertex alpha is `1 - i^2 / n^2`. Each
  segment is a quad offset by +- the width [confirmed].
- Each frame the bolt moves its midpoints by an arc offset factor [confirmed].
- When the bolt is rebuilt, it [likely] writes its colour and a strength to a linked light.
- How the generation, branch, and subdivision counts change over time was [not found].

## Location cleared

[Cleared locations](../engine/cleared-locations.md) has the rules.
