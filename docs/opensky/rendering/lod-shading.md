---
type: Subsystem
title: LOD shading
description: How OpenSky brightens the LOD it builds, and which projected LOD snow rules it
  follows.
tags: [rendering, shading, lod]
---

# LOD shading

The game's rules are on [the Skyrim page](../../skyrim/rendering/lod-shading.md).

## Projected LOD snow

OpenSky follows the same names, default objects, and fallback. The thresholds are the INI defaults.

## Brightness of built LOD

OpenSky uses the game's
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
