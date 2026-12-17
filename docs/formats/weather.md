---
type: File Format
title: Weather records (WTHR, CLMT, REGN)
description: Field layouts of the weather, climate, and region records.
tags: [format, plugin, records, weather, climate, region]
---

# Weather records (WTHR, CLMT, REGN)

Three records drive the weather:

- `WTHR`: how one weather looks (colors, fog, wind, rain).
- `CLMT`: a climate, which is a list of weathers with chances, plus sunrise and sunset times.
- `REGN`: a region. It can replace the climate's weather list inside its area.

A worldspace names its climate in `WRLD CNAM`. An exterior cell names its regions in
`CELL XCLR`. See [record decoders](world-records.md) for those, and
[weather runtime](../engine/weather.md) for how the weather is picked and blended.

Reference: UESP [Mod File Format](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format),
pages `/WTHR`, `/CLMT`, `/REGN`. `WTHR DATA` and `NAM0` were checked against xEdit
dev-4.1.5 `Core/wbDefinitionsTES5.pas` (`wbWeatherColors`, `DATA`). The UESP `DATA` list
adds up to 18 bytes, but UESP says 19. xEdit shows two Visual Effect bytes at offsets 15
and 16, where UESP shows one "unknown".

## WTHR

### NAM0: colors

An array of 16-byte entries, one per component. Each entry is four RGBX colors: sunrise,
day, sunset, night. The count is size / 16. `Skyrim.esm` has 208, 224, and 272-byte
versions (13, 14, and 17 components). Any size that is not a multiple of 16 is ignored.

Component order (UESP and xEdit `wbWeatherColors`):

| Index | Component | Index | Component |
| --- | --- | --- | --- |
| 0 | Sky upper | 9 | Effect lighting |
| 1 | Fog near | 10 | Cloud LOD diffuse |
| 2 | Unknown (cloud layer; `PNAM` wins) | 11 | Cloud LOD ambient |
| 3 | Ambient | 12 | Fog far |
| 4 | Sunlight | 13 | Sky statics |
| 5 | Sun | 14 | Water multiplier |
| 6 | Stars | 15 | Sun glare |
| 7 | Sky lower | 16 | Moon glare |
| 8 | Horizon | | |

What the game does with some of them:

- 2 is blended by time of day, but nothing reads it.
- 9, effect lighting, takes the sunlight colour where it is zero. The test runs at load, for
  each time of day on its own, and needs all four bytes to be 0. The colour is the light from
  the sun's side on effect-lit shapes: times a dimmer of 1 and the image space's sunlight scale,
  with no `N.L` term, plus up to 4 point lights. Interiors use their directional colour instead,
  and a lightning flash does not add to it ([NIF materials](nif-materials.md)). It also lights
  region emittance.
- 10 and 11 are the ambient and diffuse colours of a second light that has the sun's
  direction; its third colour is the fog far colour. The scene keeps it as its second main
  light, but no reader of it is known, so 10 and 11 have no known visible effect. Its fog far
  colour goes into a shared block of shader values with the upper and lower sky colours.
- 13 is the emittance colour of the weather's sky statics
  ([weather events](../engine/weather-events.md#sky-statics)).
- 14 multiplies the shallow, deep, and reflection colours of the water type (`DNAM` offsets 40,
  44, and 48) and the under-water fog colour every frame ([water](../rendering/water.md)). It
  blends like the other components. A weather with a form version below 36 gets white.
- 15 colours the sun glare, times 2 from an INI setting. The glare's alpha is the sun's day fade
  times the blended `DATA` sun glare.
- 16 colours the moon cards; a black moon glare colour hides the moons
  ([celestial sky](../engine/celestial-sky.md#fade)). The moon's shadow card uses the sky-upper
  colour instead.

When `NAM0` is 192 bytes or less, fog far takes the fog near colour.

### FNAM: fog

Eight float32 values: day near, day far, night near, night far, day power, night power, day
maximum, night maximum. An older 16-byte version has only the first four. Other sizes are
ignored.

### DATA: 19 bytes

All values are uint8. A 17-byte `DATA` from an older form version has no wind direction and
range; both read as 0.

| Offset | Meaning | Conversion |
| --- | --- | --- |
| 0 | Wind speed | / 255 |
| 1-2 | Unused | |
| 3 | Transition delta | / 255 * 0.25 |
| 4 | Sun glare | / 255 |
| 5 | Sun damage | / 255 |
| 6 | Precipitation begin fade in | / 255 |
| 7 | Precipitation end fade out | / 255 |
| 8 | Thunder begin fade in | / 255 |
| 9 | Thunder end fade out | / 255 |
| 10 | Thunder frequency | Raw. 255 is low, 15 is high |
| 11 | Classification flags | Below |
| 12-14 | Lightning RGB | / 255 |
| 15 | Visual effect begin | / 255; the transition progress at which the new effect starts |
| 16 | Visual effect end | / 255; the progress at which this weather's effect stops when it fades out |
| 17 | Wind direction | / 255 * 360 degrees |
| 18 | Wind direction range | / 255 * 180 degrees |

Classification: at most one of `0x01` pleasant, `0x02` cloudy, `0x04` rainy, `0x08` snow.
None set means no class. A 17-byte `DATA` has no wind direction bytes, and the game gives it
zero wind. A `DATA` of another size is ignored.

### DALC: directional ambient

Four `DALC` fields, in the order sunrise, day, sunset, night. Each is 32 bytes (xEdit
`wbAmbientColors`): six RGBX colors for +X, -X, +Y, -Y, +Z, -Z, one specular RGBX, and one
float32 scale. Some community notes call the scale a Fresnel or specular power. With fewer
than four full `DALC` fields, OpenSky has no time-of-day mapping and ignores them all.

A `DALC` of 24 bytes is the older layout: the six colours only, with no specular and no
scale. xEdit reads a struct with missing trailing members the same way. `Skyrim.esm` has
one weather in this layout, the test weather `TESTCloudyRain`.

### Clouds, sounds, and links

Source: xEdit `dev-4.1.6` (commit `9fb0168`) `wbRecord(WTHR, ...)` and the `wbWeather*` helpers. A
weather has 32 cloud layers. Layer textures use the signatures `00TX` to `@0TX` (layers 0 to 16) and
`A0TX` to `O0TX` (layers 17 to 31): the first byte counts, the rest spell `0TX`.

| Field | Size | Meaning |
| --- | --- | --- |
| `LNAM` | 4 | Max cloud layers |
| `MNAM` | 4 | Precipitation, an `SPGD` ([environment shading](environment-shading.md)) |
| `NNAM` | 4 | Visual effect, an `RFCT` ([visual effects](visual-effects.md), [weather](../engine/weather-events.md#weather-visual-effect)) |
| `RNAM`, `QNAM` | 32 | Y and X speed per layer, uint8; 127 is no movement. xEdit shows `(raw - 127) / 1270`; the game's speed is in [weather](../engine/weather.md#clouds) |
| `PNAM` | 512 | Color per layer: 4 times of day, RGBA bytes |
| `JNAM` | 512 | Alpha per layer: 4 floats |
| `NAM1` | 4 | Disabled layers, one bit per layer |
| `SNAM` | 8 | A sound and its type (0 default, 1 precipitation, 2 wind, 3 thunder); repeated ([weather sounds](../engine/weather-events.md#weather-sounds)) |
| `TNAM` | 4 | A sky `STAT`; repeated ([sky statics](../engine/weather-events.md#sky-statics)) |
| `IMSP` | 16 | 4 `IMGS`, one per time of day ([image spaces](image-spaces.md)) |
| `HNAM` | 16 | 4 `VOLI`, one per time of day |
| `NAM2`, `NAM3` | 16 | Glare: 4 RGBA colors. `NAM3` fills the sun glare (component 15) and `NAM2` the moon glare (component 16), the reverse of the common names. Only 10 weathers, all with a 14-component `NAM0`, have them |
| `MODL` | model group | Aurora mesh |
| `DNAM`, `CNAM`, `ANAM`, `BNAM` | zstring | Older names for the layer 0 to 3 cloud textures |
| `ONAM` | 4 | Older cloud speeds, one byte per layer for layers 0 to 3 |

`DNAM`, `CNAM`, `ANAM`, and `BNAM` set the same texture as `00TX` to `30TX`, and `ENAM` the same
as `40TX`. When a record has both, the later field wins. After load, every layer without a texture
is disabled, added to the `NAM1` bits. `ONAM` sets the speeds of layers 0 to 3: each byte `b`
becomes `b / 2 + 127` in the `RNAM` scale, and a later `RNAM` overrides it. One `Skyrim.esm`
weather uses the older fields, with no `00TX` and no `RNAM`. OpenSky folds the older fields
into the layers in the same way.

The layers draw on the shapes of `meshes\sky\clouds.nif`. Its 29 `BSTriShape` blocks are in layer
order: each shape's texture on the install matches the texture of the layer with the same index in
the vanilla weathers. The shapes' vertex colours are (1, 0, 0, a). Only the alpha, an edge fade, is
meaningful.

One `PNAM` on the install is 64 bytes (4 layers), from an older form version. A `NAM0`,
`FNAM`, or `DATA` of an unknown size is tallied.

## CLMT

| Field | Meaning |
| --- | --- |
| `EDID` | Editor ID |
| `WLST` | Weather list. 12-byte entries: weather FormID, uint32 chance in percent, global FormID (0 = none) |
| `TNAM` | Timing, 6 bytes, below |
| `FNAM` | Sun texture path |
| `GNAM` | Sun glare texture path |
| `MODL` | Night sky model path. `MODT` is skipped |

The chances in `WLST` add up to 100. A `WLST` size that is not a multiple of 12 is ignored.
UESP and xEdit do not say what the global does. OpenSky's choice is on the
[weather runtime](../engine/weather.md) page.

`TNAM`: sunrise begin, sunrise end, sunset begin, sunset end (uint8 each, times 10 gives
minutes after midnight), volatility (0 to 100), and a moons byte. In the moons byte, bits
0-5 are the phase length in days, `0x40` is Masser, and `0x80` is Secunda.

## REGN

A region has data areas. Each area is an `RDAT` header followed by fields for that area.
OpenSky remembers the type of the last `RDAT` and gives the next fields to it.

| Field | Meaning |
| --- | --- |
| `EDID` | Editor ID |
| `WNAM` | Worldspace FormID |
| `RCLR` | Map color in the editor, RGBX |
| `RDAT` | 8 bytes: uint32 type, uint8 flags (`0x01` override), uint8 priority, uint16 0 |
| `RDWT` | Weather area only. 12-byte entries: weather FormID, uint32 chance in percent, global FormID (not used) |
| `RDSA` | Sound area only. 12-byte entries: sound FormID, uint32 weather conditions, float32 chance |
| `RDMO` | Region music, a `MUSC` FormID |

Area types: 2 objects, 3 weather, 4 map, 5 landscape, 6 grass, 7 sound. A short `RDAT`
drops the area.

`RDSA` details: the sound is an `SNDR` or an old `SOUN` marker. The conditions are
`0x01` pleasant, `0x02` cloudy, `0x04` rainy, `0x08` snowy, and no bits means every
weather. The chance is a weight from 0 to 1. In `Skyrim.esm` it runs from 0.01 to 1.0.

`RDMO` is read in any area, because UESP says it "can appear with RDSA under same RDAT or on
its own". A wrong size or a null link is skipped, and an earlier value stays. See
[music records](music.md).

`RDWT` or `RDSA` with a size that is not a multiple of 12, or outside its area type, is skipped.
`RPLI` opens an area with its uint32 edge falloff, and each `RPLD` after it adds float32 X, Y points
to that area. `RDMP` is the map name (lstring); see below. `RDOT` object data is a list of 52-byte
entries. The game builds no area for type 2 (objects), so it throws every `RDOT` after such an
`RDAT` away at load, and no region places objects in play. 70 of the 362 regions in the load order
have `RDOT`. OpenSky keeps the field raw. At run time the game builds areas only for types 3, 4, 5,
6, and 7. `RDGS` is a list of 8-byte grass entries: a `GRAS` FormID and an `LTEX` landscape texture
FormID (xEdit). The game builds the region's grass list from it at load, but nothing reads that
list. Grass comes only from the land texture's `GNAM`
([grass](../engine/grass.md#the-games-texture-rule)). OpenSky reads the list and places no grass
from it either. A list whose size is not a multiple of 8 is left unread. `RDMD` comes from Oblivion
and Skyrim SE does not use it.

`RDMP` names a place in an exterior world. The game takes the first of these that gives a name:

1. When a cell is loaded at the point: the map name of that cell's regions, merged by priority,
   else the cell's name.
2. When no cell is loaded there: the map name of the highest-priority region whose area holds the
   point. A region with the override flag beats one without.
3. The world's name.
4. The built-in text "Wilderness".

This name is the location the load menu shows for a save, the name of a map entry with no name
of its own, and the name a general location lookup gives for a reference.

OpenSky uses the name for a save's location and for a map marker without a name. A save asks
the player's cell, and a marker asks the regions that hold its position. The last answer is the
`sDefaultCellName` setting, "Wilderness". A general location lookup for a reference is not
built. Seven vanilla regions
have an `RDMP`: Markarth, Riften, Solitude, Whiterun, Windhelm, and "Skyrim" twice. `ICON` is kept
in the region's land data and never read; three regions have `Trees\CanopyShadow.dds`.

## Vanilla Skyrim.esm

84 `WTHR`, 6 `CLMT`, and 317 `REGN` records decode. Every `WTHR DATA` is 19 bytes. Every
weather FormID in `WLST` and `RDWT` points at a `WTHR`. 53 regions have weather areas.
