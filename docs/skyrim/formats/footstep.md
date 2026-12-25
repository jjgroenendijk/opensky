---
type: File Format
title: Footstep records
description: Skyrim SE FSTP, FSTS, IPDS, and IPCT fields, the reversed XCNT and DATA order of
  a footstep set, ARMA SNDD, and the chain from animation tag to sound.
tags: [format, plugin, audio, footstep]
---

# Footstep records

When the player's behavior graph sends the event `FootLeft`, which sound plays? Four records
answer this: `FSTP` footstep, `FSTS` footstep set, and the impact pair `IPDS` and `IPCT`.

Sources: UESP [`FSTP`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/FSTP),
[`FSTS`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/FSTS),
[`IPDS`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/IPDS), and
[`IPCT`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/IPCT). Field sizes, signs, and
array order checked against xEdit `dev-4.1.6`
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
(`wbRecord(FSTP, ...)` and `wbRecord(FSTS, ...)` at lines 7093-7124, `ARMA SNDD` at line
4216) and against `Skyrim.esm`.

## The chain

```text
behavior graph event name ("FootLeft")
  -> FSTP with that ANAM tag, in the FSTS list for the current gait
  -> IPDS named by the footstep's DATA
  -> IPCT paired with the material under the foot
  -> SNDR named by the impact's NAM1 for the player's own step, else by its SNAM
  -> the sound file
```

Every link may be missing in the data. See audio for the runtime.

## FSTP

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `DATA` | FormID | Impact data set (`IPDS`) |
| `ANAM` | zstring | Tag that the behavior graph sends |

The tag is spelled exactly like the event in `0_master.hkx`. It is not an `AACT` action.
Vanilla has 20 tags across its 116 `FSTP` records, for example `FootLeft`, `FootRight`,
`FootLeft2`, `FootScuffLeft`, `FootSprintLeft`, `JumpUp`, `JumpDown`, the four-legged
`FootFront` and `FootBack`, and creature tags such as `NPCWolfBark` and `NPCFoxBreatheRun`.
So a footstep is a general "sound on animation tag" hook. Vanilla uses it for a dog's bark
too.

## FSTS

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `XCNT` | 5 x uint32 | Counts: walking, running, sprinting, sneaking, swimming |
| `DATA` | FormID list | Lists: swimming, sneaking, sprinting, running, walking, end to end |

### XCNT and DATA use opposite orders

`XCNT` lists its counts with walking first. `DATA` stores the lists with swimming first.
UESP gives the `XCNT` order but calls `DATA` only "end-to-end `FSTP` formids". xEdit's
`wbStruct(DATA, 'Footsteps', ...)` gives the list order, and the game data agrees with
xEdit.

`NPCWerewolfFootstepSet` (`000F23E6`) proves it. Its `XCNT` is `[4, 4, 4, 0, 0]`, and its
`DATA` has 12 FormIDs. Read swimming first, the walking list holds the werewolf's own walk
steps and its `NPCWerewolfFootJumpUpFootstep` and `NPCWerewolfFootJumpDownFootstep`. Read
walking first, the walking list holds sprint steps and the default human jump sounds. Only
the first reading makes sense.

## IPDS

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `PNAM` | 2 x FormID | Material (`MATT`) and the impact (`IPCT`) to play on it. Repeats |

Vanilla sets have one pair for each material the Creation Kit knows, 64 to 78 pairs per
set. A pair with a null impact, or a `PNAM` shorter than 8 bytes, is skipped.

## IPCT

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `SNAM` | FormID | Main sound (`SNDR`) |
| `NAM1` | FormID | Second sound (`SNDR`) |

`IPCT` also holds the visual part of an impact: `MODL` model, `DODT` decal, `DNAM` and
`ENAM` texture sets, and `NAM2` hazard. `DATA` is 24 bytes when the form version is 10 or
higher: float effect duration, uint32 orientation, float angle threshold, float placement
radius, uint32 sound level, then a flags byte (0x1 no decal data), a result byte, and two
unknown bytes. Of the flags only `0x1` has a reader: the decal takes the texture set's `DODT`,
or the defaults when it has none ([decals](../rendering/decals.md#decals)).

What the game does with them:

- `NAM1` plays in place of `SNAM` when the player hits an actor with a melee attack that is no bash
  and is not blocked, and for the player's own footsteps. Other hits on an actor and other footsteps
  play `SNAM`. A hit on a wall plays both, see
  [below](#a-melee-weapon-on-a-wall-or-an-object).
- `NAM2` is placed at a projectile impact, with the shooter as its creator.
- The angle threshold is in degrees. Its cosine, floored at 0.01, becomes the cosine every world
  decal shares ([decals](../rendering/decals.md#what-the-game-does)).
- With `ENAM`, the decal draws twice: once with the `DNAM` set and once with the `ENAM` set
  layered on top. `ENAM` adds to `DNAM` and never replaces it.
- Orientation of a projectile's impact model: 1 faces against the projectile's velocity, 2 the
  reverse velocity reflected about the surface normal, and 0 or any other value the surface
  normal. Each adds a random turn from 0 to 2π around that axis. The orientation is for the
  impact model only; the decal always lies along the surface normal.
- The effect duration is the lifetime in seconds of the impact model.
- The result: 1 destroys the projectile, 2 bounces it, 3 impales it, 4 sticks it. 0 destroys it,
  except an arrow, which sticks when the struck material has `MATT` flag 0x2 and bounces
  otherwise; with no struck material it is destroyed.
- The placement radius is read only by blood spray and blood on the ground or a wall: it is the
  divisor of the decal spacing rule, and 0 or less turns the rule off. Projectile and script
  decals use 16.
- The sound level is read when a projectile hits. It makes a sound event at the impact point for
  the shooter ([detection events](../ai/detection-events.md)).

The decal rules are on the [impacts and decals](../rendering/decals.md) page.

### A melee weapon on a wall or an object

The game tests the world at each `HitFrame` event of a swing, and only when no actor was in reach or
the one in reach is a ghost. A clip with two such events tests twice. A dead attacker tests nothing.
The rule is the same for the player and NPCs, in first and third person.

A ball with a radius of 12 units moves along a straight line, and only the nearest hit counts. The
actor's scale does not change the length:

| Weapon | Length |
| --- | --- |
| Bare hands | 64 |
| Two-handed sword, axe, or hammer | 112 |
| Every other weapon, and a bash with no weapon record | 150 |

- An NPC's line starts at eye height above its feet and is flat along its heading. The player's
  line starts at the first-person camera and follows the heading and the pitch.
- The ball meets statics, animated statics, transparent objects, clutter, weapons, projectiles,
  trees, props, ground, terrain, traps, large debris, portals, and actors. It does not meet water,
  spells, or the attacker's own body.
- When the nearest hit is an actor, no wall impact plays. The player can hit that actor. An NPC hits
  it only when it is its combat target.
- The impact comes from the weapon's `INAM` set, by the material of the struck part, or on land of
  the land texture there. Bare hands use the set of the default Unarmed weapon. A bash uses the bash
  set of the item that bashes, else the Unarmed weapon's set. No set or no entry plays nothing.
- The decal always comes. The particle does not come from the Unarmed fallback. A frame of 0.043 s or
  longer has no particle and no sound, for every attacker.
- `SNAM` starts first, then `NAM1`, both at the contact point and for every attacker. Each has its own
  distance test: the difference between the listener and the contact point has to be smaller than
  the maximum distance of the sound's output model, on x, on y, and on z.
- The object gets its `OnHit` event. The aggressor is the attacker. The source is the weapon, for a
  bash the item that bashes, and for bare hands the default Unarmed weapon. The projectile is none.
  The four flags are false, also for a power attack or a bash.
- The object takes the full damage of the swing as destruction damage, with the attack's damage
  multiplier, the attacker's perks, and a critical hit. A sneak attack, armour, and a block add
  nothing, because there is no actor to test. A bash uses the bash damage.
- A loose object gets one push at the contact point. Its direction runs from the origin of the
  weapon's attach node at the event `preHitFrame` to that origin at `HitFrame`. The node is `WEAPON`
  for the right hand; the left hand has its own. So the path is that of the grip, not of the blade.
  When the two places are at most 0.000001 units apart, there is no push. Only `preHitFrame` stores
  the first place, so a clip without that event uses the place that an earlier swing left.
  Its strength is 750 x min(weapon weight + 3, 5). Below a mass of 15 it is multiplied by mass / 15,
  and for a body part by 5. The factor to physics units is 0.0142875.
- A bash pushes the object with the same rule. Its weight is that of the item in the left hand,
  such as a shield or a torch. With an empty left hand it is the item in the right hand, and without
  any item 0. The path is that of the right hand's node, also for a shield and a torch. Only attack
  data with the left hand flag ([attack data](../combat/attack-data.md)) takes the left node.
- The order is push, `OnHit`, decal, particle, sound, damage. Just before the damage, a movable
  object takes the attacker as the actor responsible for it.
- The hit does not stop the swing, and it makes no detection event. Each swing, hit or miss, sets
  the attacker's sound level to that of the weapon. Bare hands use the attacker's own level.

## ARMA SNDD

`ARMA SNDD` is an `FSTS` FormID (xEdit `wbFormIDCk(SNDD, 'Footstep Sound', [FSTS, NULL])`).
The game reads it on every armature of the body, skin included, and plays each different set. In
vanilla nearly every humanoid set is on an armature that covers the feet. That is why bare feet,
light boots, and heavy boots sound different. In vanilla, 174 of 766 `ARMA` records have one. See
[actor records](actors.md).

## Surface material

The `IPDS` table is keyed by material, and the surface under the foot gives the material.
A collision mesh names its material by a hash of the Creation Kit name. Exterior ground
names it through the `MNAM` of the winning `LTEX`. Both lead to one `MATT` FormID. See
[material types](material-type.md). Snow, wood, grass, and gravel sound different
because they are different `PNAM` pairs.

## Vanilla Skyrim.esm

| Record | Count |
| --- | --- |
| `FSTS` | 35 |
| `FSTP` | 116 |
| `IPDS` | 220 |
| `IPCT` | 515 |
| `ARMA` with `SNDD` | 174 |

The humanoid sets are `DefaultFootstepSet` (`00012F16`), `FSTBarefootFootstepSet`
(`00021468`), `FSTArmorLightFootstepSet` (`00021486`), and `FSTArmorHeavyFootstepSet`
(`00021487`). The other 31 are creatures. Each humanoid set has six footsteps per gait: a
left and right step, a left and right scuff, and the two jump tags. The swimming list is
empty, so a swimming player makes no footstep sound in vanilla either.

The sound files are `.wav`, not `.xwm`. For example, the walking `FootLeft` of
`DefaultFootstepSet` plays
`sound\fx\fst\npc\stonesolid\walk\l\fst_npc_stonesolid_walk_01.wav` for an NPC. See
[WAV](wav.md). The vanilla `Player` wears iron boots, so it uses
`FSTArmorHeavyFootstepSet`.
