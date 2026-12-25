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
| `MODL` | model group | The blast mesh. Without it only the placed object is made |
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

Only two things throw `DEBR` pieces: a destruction stage, with its `DSTD` debris count as the
asked total, and a body part that explodes, with its explodable debris count. An explosion never
does ([destruction](../scripting/papyrus-destruction.md#in-the-game)).

Pieces are handled in record order. Each gets n = percentage × total ÷ 100, rounded down, and a
running sum of the copies given so far is kept:

- With n of 1 or more, the piece spawns n times, whatever the sum is, and n is added to it.
- With n of 0, the piece spawns once only while the sum is below the total, and 1 is added.
  Otherwise it is skipped.

So the copies can add up to more than the total. Examples: total 6 and three pieces at 10% gives
one copy of each. Total 2 and three pieces at 10% gives 1, 1, then none. Total 6 with a piece at
100% then one at 10% gives 6, then none.

Each copy faces a random direction: three random numbers from -1 to 1, made unit length, so the
whole sphere. The spawn also takes a size factor: the reference's scale for a destruction stage,
or the actor's scale × the body part's debris scale.

- With flag `0x01` a piece is physics debris. The direction sets only its heading and pitch. It
  starts with no speed and no spin. Its collision layer and its motion are those of its NIF. Each
  piece gets a [collision group](nif-collision.md) of its own, so the pieces of one burst collide
  with each other, and with the broken object, when their layers collide. The bodies inside one
  piece do not. All copies start at the same point, and nothing prevents that overlap: the
  contacts push them apart. A
  piece whose body can move falls under physics and tumbles when it lands. A piece with a fixed
  body, such as `IceChunk01.nif` with a mass of 0, is not moved, and neither is a piece without a
  rigid body: it shows and has no speed. Its size is the factor. It lives 90 s and fades out over
  the last 1.0 s. The game caps some physics debris at 25, removing the oldest, but `DEBR` pieces
  are not entered in that list, so the cap does not limit them. The 1.0 s and the 25 are built-in
  game settings that no master file sets.
- The fade is linear: over the last second the piece's opacity is its remaining life ÷ 1.0, so it
  falls in a straight line from 1 to 0. The game sets it as the alpha of the material of every
  mesh of the piece. It only lowers alpha, so a material that is already more transparent keeps
  its value. A mesh that shares its material gets its own copy first, so other pieces do not
  fade with it. The fade does not change the piece's size. Example: 89.5 s after it spawns, a
  piece draws at half opacity.
- Without the flag a piece is a particle object for show: no collision and no speed. It faces
  the direction with a random roll about it, its size is 10 × the factor, and it is removed at
  10 s with no fade. It spawns only in a loaded, attached cell.

On the masters 29 pieces have the flag and 21 do not.
