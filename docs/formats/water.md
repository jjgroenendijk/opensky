---
type: File Format
title: Exterior water records
description: CELL, WRLD, and WATR fields that place and color exterior water.
tags: [format, plugin, water, cell, worldspace]
---

# Exterior water records

OpenSky draws exterior water as one flat plane per cell. This page lists the record fields
it reads for that plane. The record container is described in
[ESM/ESP plugin container](esm.md).

Sources:

- UESP pages for [CELL](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CELL),
  [WRLD](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/WRLD), and
  [WATR](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/WATR).
- xEdit `dev-4.1.6`, `Core/wbDefinitionsTES5.pas`: `CELL XCLW`/`XCWT`, `WRLD`
  `DNAM`/`NAM2`/`PNAM`, and the 228- and 232-byte `WATR DNAM`. Used to confirm offsets and
  the parent flags.

## CELL

Bit `0x0002` of `CELL DATA` means the cell has water. Without it, there is no plane.

| Field | Type | Meaning |
| --- | --- | --- |
| `XCLW` | float32 | Water height for this cell |
| `XCWT` | FormID | Water type (`WATR`) for this cell |

`XCLW` `0x7F7FFFFF` (the largest float) means "use the worldspace water height". xEdit shows
it as `Default`, and its loader writes it for an exterior water cell with no `XCLW`, with the
comment that the game then takes the height from the `WRLD`. The install agrees: 16,234
exterior cells in `Skyrim.esm` set the has-water bit with this value, open sea cells among
them, and their land crosses the worldspace's default water height at the coast.

Three other patterns mean "no water": `0x4F7FFFC9` and `0xCF000000`, which the Creation Kit
writes by mistake, and `0xFF7FFFFF` (the lowest float), which xEdit notes as an invalid
value. These do not fall back to the worldspace. Other values that are not finite numbers
are rejected. A cell with no `XCLW` uses the worldspace water height.

### Water type

A cell's water type comes from one rule:

1. The cell's own `XCWT`.
2. For an exterior cell, the worldspace's water type ([parents](#wrld-defaults-and-parents)).
3. Otherwise `DefaultWater`, the `WATR` with the fixed FormID `0x18` in `Skyrim.esm`. The game
   finds it by that FormID, not by its editor ID. An interior cell with no `XCWT` always gets it.

The rule does not check the has-water bit. Everything that needs a cell's water type uses it: the
plane's look, the currents, the [water sound](#water-sound), the splash when an actor falls in,
the damage of damaging water, and the dangerous-water tests. How deep an actor is under water
uses only the water height, not the type.

## WRLD defaults and parents

`WRLD DNAM` is two float32 values: default land height, then default water height. `NAM2`
is the default `WATR` FormID. `WNAM` points at a parent worldspace. `PNAM` is a uint16 of
flags that say what to take from the parent:

- `0x0001`: use the parent's land data, so `DNAM` and its water height.
- `0x0008`: use the parent's water data, so `NAM2`.

OpenSky follows parents by FormID and stops on a loop. The `CELL` fields always win over the
worldspace values.

For the water type, the game walks up while the worldspace has a parent and bit `0x0008`. It
stops at the first worldspace without the bit and takes its `NAM2`; with no `NAM2` there, the
type is `DefaultWater`. So a child with the bit ignores its own `NAM2`. The LOD water type
(`NAM3`) follows bit `0x0002` the same way and also falls back to `DefaultWater`.

## Distant water

Past the loaded cells, the sea is drawn at the `WRLD` LOD water height (`NAM4`) with the LOD
water type (`NAM3`), both from the worldspace that gives the LOD data. Without `NAM4` the
default water height applies. A worldspace with the `DATA` "no LOD water" bit (`0x08`) has
none. The planes cover the area of the worldspace's `lodsettings` file, less the bounding box
of the loaded cells, which draw their own water. Without these planes, the distant sea
would show bare seabed.

## WATR colors and surface

In Skyrim SE, `WATR DNAM` is 228 or 232 bytes. OpenSky reads only these two sizes and skips
any other. Both sizes share these offsets. Each color byte maps to 0...1.

| `DNAM` offset | Type | Meaning |
| --- | --- | --- |
| 16 | float32 | Sun specular power |
| 20 | float32 | Reflectivity amount |
| 24 | float32 | Fresnel amount |
| 32, 36 | float32 | Above-water fog near and far plane |
| 40 | RGBX | Shallow color |
| 44 | RGBX | Deep color |
| 48 | RGBX | Reflection color |
| 72, 76, 80, 84 | float32 | Displacement starting size, force, velocity, falloff |
| 88 | float32 | Displacement dampener; the water shader uses it as the displacement normal scale |
| 96 | float32 | Noise falloff: where the reflection fade starts, clamped to 1 to 8191; the fade ends at 8192 units ([water](../rendering/water.md#the-games-water-shader)) |
| 100 | float32 x3 | Noise wind direction, one per layer, in degrees |
| 112 | float32 x3 | Noise wind speed, one per layer |
| 132 | float32 | Above-water fog amount, used as the fog power `max(4 x value, 1)` |
| 140, 144, 148 | float32 | Under-water fog amount, near plane, far plane; the fog does not read the amount, and its colour is the shallow colour ([water](../rendering/water.md#under-the-water)) |
| 152 | float32 | Refraction magnitude |
| 172 | float32 x3 | Noise UV scale, one per layer |
| 184 | float32 x3 | Noise amplitude scale, one per layer |
| 196 | float32 | Reflection normal strength `k`: the reflection normal is `(k N.xy, 1 - k + k N.z)` |
| 200 | float32 | Sun sparkle magnitude |
| 204 | float32 | Sun specular magnitude |
| 224 | float32 | Sun sparkle power |
| 228 | float32 | Flowmap scale (232-byte size only; [flow maps](../rendering/water.md#flow-maps)) |

These offsets follow the field order of the UESP WATR page and xEdit dev-4.1.6
`wbDefinitionsTES5.pas`. xEdit names the rest of `DNAM`, and OpenSky does not read it:

| `DNAM` offset | Type | xEdit name | Vanilla values |
| --- | --- | --- | --- |
| 0, 4, 8, 12 | float32 | Wind velocity, wind direction, wave amplitude, wave frequency (unused) | |
| 28, 92, 124, 128, 136 | float32 | No name | 92 is 0.05 in every record |
| 52 | uint8, then 3 unused bytes | Texture blend | 0 or 50 |
| 56, 60, 64, 68 | float32 | Rain simulator (unused) | 0.1, 0.6, 0.985, 2 in every record |
| 156, 160, 164, 168 | float32 | Point-light specular: power, a value used as `max(0.1 x value, 1)`, radius, brightness | |
| 208, 212, 216, 220 | float32 | Depth properties: reflections, refraction, normals, specular lighting | 0 to 1 |

The game never reads offsets 0 to 12, 56 to 68, and 92. The meaning of 52 is not known. The
four depth properties blend a weight from 1 towards a depth share
([water](../rendering/water.md#the-games-water-shader)):

| Offset | Weight | Depth share |
| --- | --- | --- |
| 208 | Reflection `dR = lerp(1, sPath, value)` | `sPath = saturate(path under the surface / fog far)` |
| 212 | Refraction `dRf = lerp(1, sPath, value)` | The same |
| 216 | Normal `dN = lerp(1, sVert, value)` | `sVert = saturate(vertical depth below the plane / fog far)` |
| 220 | Specular `dS = lerp(1, sVert, value)` | The same |

The depth normals value at 216 scales the flow normal by depth
([flow maps](../rendering/game-screen-effects.md#water-flow-maps)). It is 0.25 in the vanilla
river flow types and 0.1 in the default flow types.

The bytes at 52 to 68, which the UESP page leaves unnamed, are the texture blend byte and the
rain simulator. The game never reads the rain simulator, and every vanilla record keeps its
defaults. The
[Creation Kit WaterType page](https://ck.uesp.net/wiki/WaterType) describes neither the
texture blend nor the specular and depth fields. The fields around `DNAM`, such as
opacity, flags, material, sounds, velocities, and noise texture paths, are read as xEdit dev-4.1.6
names them. The game reads them this way:

- `TNAM` is the material and `SNAM` the open sound, each a FormID.
- `GNAM` holds up to 3 related-water FormIDs, in this order: daytime, nighttime, under water.
  Bytes after the third are ignored.
- `GNAM`, `TNAM`, and `FULL` have no use while the game runs. The game never switches a water to
  a related water by the hour or under water, and all 58 vanilla `GNAM` lists are empty. Under
  water uses the current water's own `INAM` and fog ([water](../rendering/water.md)).
- `MNAM` is skipped.
- `DNAM` is read up to 232 bytes, and a shorter `DNAM` is accepted.
- An older record with a `DATA` field in place of `DNAM` sets six defaults: 100, 100, 100, 1.0,
  0.5, and 0.25.
 The [water renderer](../rendering/water.md) uses `ANAM` opacity and `NAM0` linear
velocity. A cell with a missing or unknown `WATR` gets fixed fallback colors.

Vanilla values (Skyrim.esm, 2026-10-08): wind directions lie in 0...360, wind speeds in
0.007...0.45, UV scales in 100...10000, amplitudes in 0...1, and sun specular powers in
1000...8400. Rivers such as `RiverWaterFlowNE` (`0E717C`) set `ANAM` 50 and a `NAM0` velocity of
about 3 units per second. Creeks set `ANAM` 0. All 58 `WATR` records of the install name
`NAM2`-`NAM4` (2026-11-05): 55 name `Data\Textures\Water\DefaultWater.dds` three times and 3
name `DLC2TenticleTile_n.dds`. 4 of them also name `RiverFlow.dds` in `NAM5`.

`NNAM` is the older noise texture field. Each `NNAM` sets all three noise layers to its path, so
with several `NNAM` fields the last one wins, unless a `NAM2` to `NAM4` comes after it. In
`Skyrim.esm`, 31 `WATR` records carry three identical `NNAM` fields. `Update.esm` overrides all 31
with `NAM2` to `NAM4`. OpenSky reads `NNAM` in the same way.

Real data check: `WhiterunExterior17` (Tamriel 5,-4) has water and gives one plane.

## Water sound

`SNAM`, the open sound, is one water ambience around the listener. It does not come from each
water plane or each placed water. It runs only outdoors, in a loaded worldspace; in an interior
it fades out, so an interior water type's `SNAM` plays nothing.

The sound is the `SNAM` of the [water type](#water-type) of the cell under the listener. A water
type with no `SNAM`, or no loaded cell under the listener, changes nothing that frame, so a
playing sound keeps its last place and level. When the sound changes, the old one fades out.

```mermaid
flowchart TD
    A[Each frame: test the next of 64 grid points] --> B{Its cell has water and the ground there is at or below the water height?}
    B -- yes --> C[Store the point at its ground height]
    B -- no --> D[Drop stored points farther than R]
    C --> D
    D --> E{More than 8 points?}
    E -- yes --> F[Drop the farthest] --> G
    E -- no --> G{Any points left?}
    G -- no --> H[Fade both sounds out over 5 s]
    G -- yes --> I[Place the sound at the points' average, half-way from last frame's place]
```

- R is the maximum distance of the sound's output model. The river sound `AMBWaterRiverLPSD`
  uses `SOMStereoRad04000`, so R is 4000.
- The grid is 8 by 8 points, 2R/7 apart, over the square from -R to +R around the listener. One
  point is tested per frame, so a full pass takes 64 frames. The distance test is in 3D.
- Two copies of the sound play at the same place. Copy B always plays; copy A plays only when the
  water's `FNAM` bit 0x04 is set, which no vanilla record does. With bit 0x04, B gets 22 dB more
  attenuation. With n stored points, B plays at n/16 and A at 1 - n/16.
- A copy starts with a 3 second fade in and stops with a 5 second fade out. It loops only if its
  descriptor loops; the river sound does.
- The camera under water is not checked here. The river sound's category, `AudioCategoryAMB`,
  is muted under water ([sound mix](../engine/sound-mix.md)).

For example, a listener on a river bank with 4 stored points hears the river at 4/16 = 0.25 of its
level, at the middle of those 4 points. In `Skyrim.esm`, 9 of the 34 `WATR` records have an
`SNAM`.
