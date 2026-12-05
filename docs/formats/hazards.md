---
type: File Format
title: Hazard records
description: Skyrim SE HAZD hazard fields and the PHZD and PGRE placed hazards and projectiles.
tags: [format, plugin, magic]
---

# Hazard records

A hazard is a lasting area effect, such as a fire patch or a poison cloud. `HAZD` is the
base record. `PHZD` places a hazard in a cell, and `PGRE` places a projectile.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## HAZD

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `OBND` | 12 bytes | Object bounds |
| `FULL` | lstring | Name. The game keeps it; no reader is known |
| `MODL`, `MODT` | model group | The hazard mesh |
| `MNAM` | FormID | `IMAD` image-space modifier |
| `DATA` | 40 bytes | See below |

`DATA` is always 40 bytes on the install (51 records).

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | uint32 | Limit: how many may exist at once |
| 4 | float | Radius |
| 8 | float | Lifetime in seconds |
| 12 | float | Image-space radius |
| 16 | float | Target interval |
| 20 | uint32 | Flags: 0x01 affects player only, 0x02 inherit duration from spell, 0x04 align to impact normal, 0x08 inherit radius from spell, 0x10 drop to ground |
| 24 | FormID | `SPEL` |
| 28 | FormID | `LIGH` |
| 32 | FormID | `IPDS` |
| 36 | FormID | `SNDR` |

A null FormID reads as no link.

## PHZD and PGRE

Both use the placed-reference layout of [placed references](placed-references.md):
`NAME` base, `DATA` position and rotation, `XSCL`, `XESP`, `XOWN`, `XEZN`, `XLKR`, and
`VMAD`. `NAME` names a `HAZD` for `PHZD` and a `PROJ` for `PGRE`. The install holds 394
`PHZD` and 44 `PGRE` records; 369 `PHZD` carry an `XESP` enable parent.

Every vanilla `PGRE` places a trap rune: a lobber projectile with the explosion and alternate
trigger flags (`0x6`), such as `TrapRuneFrostProjectile`. One has an `XSCL` (0.73), five have
an `XOWN`, all of them trap runes, and none has a `VMAD`. Of the `PHZD`, 245 have an `XSCL`
(0.27 to 3.06), none has an `XOWN`, and three have a `VMAD`. All three run
`MQTotWHazardSCRIPT`, whose script handles `OnHit` and `OnTriggerEnter`, so the authors
expected a placed hazard to get hit and trigger events.

The game stores `XSCL` as a whole number of hundredths, rounded: 1.234 becomes 1.23. On a
`PHZD` or a `PGRE` the scale changes only the model size. It does not change the hazard radius,
the image-space radius, the light, the rune's trigger radius, the projectile's collision, or the
explosion. Nothing reads the `HAZD` image-space radius at offset 12.

A hazard made by a launch, such as from a spell or an explosion, takes the radius and lifetime the
launch gives; the lifetime may be unlimited. Without them it falls back to the `HAZD` values, and
only a launch applies the `HAZD` count limit. A placed `PHZD` behaves like this:

- It takes the `HAZD` radius, has no time limit, and counts toward no limit.
- With `HAZD` flag `0x10` (drop to ground), the first time its model loads the game casts a ray
  from 32 units above it straight down, and moves the hazard to the hit point.
- Every `HAZD` target interval, and only while its cell is attached, every actor in high
  process within the radius (3D distance) gets the spell, unless flag `0x01` (affects player
  only) is set; the player is always tested. A target that already has the spell is skipped.
- It has no creator, so a temporary caster casts the spell, not the hazard reference.
- No hazard rule sends `OnHit` or `OnTriggerEnter` to its scripts, and its own spell hits do not
  name it as the attacker. A script on it gets these events only as any reference does: `OnHit`
  when its model has collision and something hits it, `OnTriggerEnter` when its model has a
  trigger-layer shape.

A placed `PGRE` rune becomes a live lobber projectile with no shooter:

- It gets no launch speed, and all rune projectiles have gravity 0, so it does not move. It keeps
  its own rotation; only a rune cast at run time turns to lie flat on its surface. It never
  expires: the lobber age limit applies only to objects made at run time.
- It is armed at once. Each frame until it triggers, it tests actors in high process: alive, and
  within the `PROJ` alternate-trigger proximity (150 on every rune), times
  `fMineExteriorRadiusMult` (1.6) in an exterior cell, by 3D distance.
- With no shooter, the rune's owner stands in: its `XOWN`, or else the cell's owner. The owner
  counts only when it is a faction, and no member of that faction (rank 0 or more) sets the rune
  off. The shooter sets off its own rune only when `iProjectileMineShooterCanTrigger` is above 0
  (0 in `Skyrim.esm`). Whether a rune with no shooter that goes off counts as a crime is not
  known.
- The player is tested only when no other actor set it off. The chance starts at 100, and the
  perk entry point for the mine explode chance changes it (Light Foot). A roll of 0 to 99 at or
  above the chance makes that rune ignore the player for good.
- Once set off, a countdown of `fMinesDelayMin` (0.2 s) runs while a node of the model blinks,
  from a slow interval to a fast one, and then the rune explodes. While nothing is in range, a
  playing countdown sound stops.
- Runes have `PROJ` flags `0x6` only, so they cannot be picked up (`0x40`) or disarmed (`0x20`).

## Links

The hazard store resolves the `DATA` spell, light, impact data set, and sound, and the
`MNAM` image-space modifier, relative to the plugin that holds the hazard. A link that
resolves to an identity no indexed record has is counted as dangling.

On the five masters none of the 51 `HAZD` records has a dangling link.
