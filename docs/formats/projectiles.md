---
type: File Format
title: Projectiles (PROJ)
description: PROJ DATA layout — flight, gravity, sounds, and optional trailing links.
tags: [format, plugin, records, projectile, archery]
---

# Projectiles

A PROJ is what an AMMO or a spell launches. Everything the flight needs is in one `DATA`
struct. How arrows fly is on [archery](../engine/archery.md). The AMMO that names a projectile
is on [item records](item-records.md).

Sources: UESP [`/PROJ`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/PROJ) and xEdit
`dev-4.1.6` `wbDefinitionsTES5.pas` `wbRecord(PROJ, ...)` at line 5449, `DATA` at 5454.

## DATA

UESP and xEdit agree on every member. Vanilla writes 92 bytes:

| offset | type | meaning |
| --- | --- | --- |
| 0x00 | uint16 | flags: `0x01` hitscan, `0x02` explosion, `0x04` alternate trigger, `0x08` muzzle flash, `0x20` can be disabled, `0x40` can be picked up, `0x80` supersonic, `0x100` pins limbs, `0x200` passes through small transparent, `0x400` no combat aim correction, `0x800` rotation |
| 0x02 | uint16 | kind: `0x01` missile, `0x02` lobber, `0x04` beam, `0x08` flame, `0x10` cone, `0x20` barrier, `0x40` arrow |
| 0x04 | float32 | gravity, a multiplier on world gravity |
| 0x08 | float32 | speed, units per second |
| 0x0C | float32 | range |
| 0x10, 0x14 | FormID | light, muzzle-flash light (`LIGH`) |
| 0x18-0x20 | float32 | tracer chance, explosion proximity, explosion timer |
| 0x24 | FormID | explosion (`EXPL`) |
| 0x28 | FormID | sound in flight (`SNDR`); see below |
| 0x2C, 0x30 | float32 | muzzle-flash duration, fade duration |
| 0x34 | float32 | impact force |
| 0x38 | FormID | countdown sound (`SNDR`) |
| 0x3C | FormID | disable sound (`SNDR`) |
| 0x40 | FormID | default weapon (`WEAP`) |
| 0x44 | float32 | cone spread, degrees; 0 or less means the cone does not grow |
| 0x48 | float32 | collision radius |
| 0x4C | float32 | lifetime, seconds |
| 0x50 | float32 | relaunch interval |
| 0x54, 0x58 | FormID | decal data (`TXST`), collision layer (`COLL`); optional |

xEdit marks `DATA` "optional from element 22", the decal link, so 84 bytes is also valid.
OpenSky accepts any `DATA` of 16 bytes or more, because flags through range hold the whole
flight model, and a mod may write a short struct.
`MODL` is the model drawn in flight and `NAM1` the muzzle flash model. Their texture hash
lists, `MODT` and `NAM2`, are read but never used: both models are queued by path only
([model texture hashes](records.md#model-texture-hashes)). OpenSky reads the
light, the muzzle flash light, and the muzzle flash duration too
([what a projectile shows](../engine/spell-delivery.md#what-a-projectile-shows)).
UESP calls 0x3C "uint32 always 0"; xEdit calls it `Sound - Disable`. The offset is the same.
"Always 0" describes vanilla data, not the field, so OpenSky follows xEdit. `VNAM` is the
sound level. A value above 4 loads as 1 (normal). The levels map to detection amounts: 0 loud
(100), 1 normal (50), 2 silent (`iSoundLevelSilent`, 10 in `Skyrim.esm`), 3 very loud (200), and
any other value 0. A projectile's noise is heard within 1024 units when the player shot it, and
512 when an NPC did. A projectile impact makes a noise at the impact point at the level of its
impact (`IPCT`) sound, with the shooter as the noise maker, when the shooter is an actor with AI.
No reader of `VNAM` itself was found. A cast spell makes a noise at the caster at the casting
sound level of its costliest effect.

The sound in flight starts when the projectile's model loads, at launch, and is attached to the
model, so it follows the projectile. For a projectile the player did not fire, each frame the
game takes the line through this frame's flight step and the point on it closest to the
listener. The line is not clamped to the step, so the point can lie ahead of the projectile or
behind it. The sound is in range when the `SNDR`'s output model (`SOPM`) attenuates with distance
and that point is closer than the `ANAM` maximum distance (4000 by default); an output model that
does not attenuate is always in range, and a sound with no output model never is. The `SNDR`
conditions, run on the player, must pass too. In range, the sound moves to that point and plays
again, and a sound that is no longer valid is made again, so a fly-by can start a sound that never
started; this gives a fly-by. Each projectile has one sound, with no count limit. Example: an
arrow flies from 10 units to 90 units along x past a listener at (50, 30, 0); its sound plays at
(50, 0, 0), 30 units away. The game does not force a loop;
the `SNDR` decides. An arrow that is already stuck when its model loads starts no sound, and an
arrow stops and releases its sound when it hits. Any other projectile releases the sound when it
ends (explodes, expires, or fades), so the sound stops following it, and stops for good when the
projectile is deleted. On the masters 163 `PROJ` set the sound; none sets the countdown or disable
sound. `FULL` is shown only in the prompt of a projectile that can be picked up
([projectiles](../engine/projectiles.md)); 44 of 236 vanilla `PROJ` have one. A reference's own
display name replaces it. With no `FULL` the name is empty; the ammo's name is never used.

What the game does with the flags:

- Muzzle flash (`0x08`): the flash shows only when the `NAM1` model path is not empty too.
- Can be disabled (`0x20`) and can be picked up (`0x40`): what activating the projectile does
  ([projectiles](../engine/projectiles.md#pick-up-bounce-and-stick-in-the-game)).
- No combat aim correction (`0x400`): an NPC's shot keeps its own aim
  ([NPC archers](../engine/archery.md#npc-archers)).
- Supersonic (`0x80`) and passes through small transparent (`0x200`): no reader was found in the
  game program.

The combat aim treats a lobber as having gravity 1, whatever this field says.

No source gives a unit for gravity. On the 20 arrow projectiles in `Skyrim.esm` it is at
most 1 while speed reaches the thousands, so it is a scale factor
([archery](../engine/archery.md)).
