---
type: File Format
title: Explosion and debris records
description: Skyrim SE EXPL explosions with their four DATA sizes, and DEBR debris models.
tags: [format, plugin, magic]
---

# Explosion and debris records

`EXPL` is a blast: light, sound, force, damage, and what it leaves behind. `DEBR` is a
list of debris meshes an explosion or a destroyed object throws.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## EXPL

| Field | Type | Meaning |
| --- | --- | --- |
| `OBND` | 12 bytes | Bounds |
| `FULL` | lstring | Name. The game keeps it; no reader is known |
| `MODL` | model group | The blast mesh |
| `EITM` | FormID | `ENCH` or `SPEL` applied to what the blast hits |
| `MNAM` | FormID | `IMAD` |
| `DATA` | 40 to 52 bytes | See below |
| `VMAD` | script data | Scripts |

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | FormID | `LIGH` |
| 4 | FormID | Sound 1 |
| 8 | FormID | Sound 2 |
| 12 | FormID | `IPDS` |
| 16 | FormID | Placed object |
| 20 | FormID | Spawn projectile |
| 24 | float | Force |
| 28 | float | Damage |
| 32 | float | Radius |
| 36 | float | Image-space radius |
| 40 | float | Vertical offset multiplier (44 bytes and up) |
| 44 | uint32 | Flags (48 bytes and up) |
| 48 | uint32 | Sound level: 0 loud, 1 normal, 2 silent, 3 very loud (52 bytes) |

A field that the `DATA` is too short to hold keeps its default: vertical offset multiplier 0,
flags 0, and sound level 1 (normal). Records with a form version below 31 use an older
conversion path, which is not described here. No `EXPL` in the five masters has a `VMAD`.

Flags: 0x01 radius units, 0x02 world orientation, 0x04 always knock down, 0x08 knock down by
formula, 0x10 ignore line of sight, 0x20 push source only, 0x40 ignore image-space swap, 0x80 chain,
0x100 no controller vibration. The install has all four sizes over 277 records.

With flag 0x01 the radius and the image-space radius are in game units. Without it, both are in feet,
and the game multiplies them by `fBSUnitsPerFoot` (22). 136 of the 137 `Skyrim.esm` records with a
flags word set it. Example: a radius of 10 without the flag reaches 220 units. A 40- or 44-byte
`DATA` has flags 0, so its radii are in feet too.

## DEBR

Each `DATA` field is one model: a uint8 percentage, a zstring path, and a uint8 flag
(0x01 has collision). A `MODT` right after it holds that model's texture hashes. The game drops
an entry whose percentage is 0 or whose path is empty. A missing flag byte counts as 0.

Each piece spawns percentage × the asked total ÷ 100 times, at least once while the total
allows, in a random direction. With flag `0x01` a piece is physics debris: it collides and
bounces, the game caps how many exist at once, and it fades out at the end, with a timer of 90.
Without it, a piece is a particle object for show: no collision, 10 × the given speed, and a
timer of 10. The timers are most likely seconds. On the masters 29 pieces have the flag and 21
do not.

## Runtime

The game's own rules, and where OpenSky differs from them, are on the
[explosions](../engine/explosions.md) page. On detonation OpenSky:

1. Damages every actor whose capsule axis is within the radius. Damage is the full `DATA`
   damage times `1 - (d / R)^2`, at distance `d` in radius `R`
   ([impulses](../engine/impulses.md#explosions)).
2. Plays sound 1 and sound 2 at the center.
3. Shows the `MODL` model at the center for 2 s.
4. Starts the `MNAM` image-space modifier. Its strength is `1 - (d / r)^2`, 0 at the
   image-space radius `r`, measured to the camera.
5. Casts the `EITM` enchantment on every actor it reached, from the shooter
   ([explosions in the game](../engine/explosions.md#damage)).
6. Places the placed object at the center, with the explosion's rotation: a `HAZD` spawns a
   hazard, a `DEBR` throws debris, and a `PROJ` is launched as one projectile along that
   rotation, with no shooter.
7. Lights the blast with the `DATA` light for the same 2 s, fading out linearly.
8. Plays the `DATA` impact data set at the center, as an impact on the ground with no
   material: its model, decal, and sound.

A projectile with the alternate-trigger flag also detonates in the air: when its flight time
reaches the `PROJ` explosion timer, or when an actor other than the shooter comes within the
proximity distance. Such a projectile leaves no stuck arrow.

Simplifications:

- Force does not push actors or loose objects. It only sets the debris launch speed.
- The spawn projectile is not used. The game resolves its FormID at load and never reads it
  again, so it changes nothing there either.
- The light's 2 s and its fade, and the impact on no material, are OpenSky's choices.
- On the install, an `EXPL` placed object is a `HAZD` 4 times, an `ACTI` 11 times, an `EXPL`
  once, and another type 23 times. None is a `DEBR`. Placed objects of other types are
  counted and skipped.

Pieces fly outward and up, fall under gravity (686 units/s²), spin, and are removed after 6 s. They
have no collision.
