---
type: File Format
title: Armor records (ARMO, ARMA, OTFT)
description: ARMO, ARMA, and OTFT layouts, the body template slot mask, and armor draw
  priority.
tags: [format, plugin, actors, armor, outfit]
---

# Armor records

An ARMO is one piece of armor or clothing. Its ARMA armatures hold the models that are drawn
on a body. An OTFT is a default outfit. The NPC_ and RACE records that name them are on
[actor records](actors.md). [Actor resolution](../actors/actor-resolution.md)
explains how the parts are picked and drawn.

Sources: UESP "Skyrim Mod:Mod File Format" pages `/ARMO`, `/ARMA`, and `/OTFT`
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format>), xEdit dev-4.1.6
`wbDefinitionsTES5.pas`, the Creation Kit wiki page "ArmorAddon", and NifTools `nif.xml`
`BSDismemberBodyPartType` for biped slot numbers.

All integers and floats are little-endian.

## ARMO

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `FULL` | lstring | name |
| `RNAM` | FormID | race, usually `0x19` DefaultRace |
| `BOD2`/`BODT` | struct | equip slots |
| `MODL` | FormID | one `ARMA`; repeated |
| `TNAM` | FormID | template armour |
| `BIDS` | FormID | block bash impact data set, an `IPDS` |
| `BAMT` | FormID | alternate block material, a `MATT` |

How the game uses them:

- `TNAM`: at load, after the template's own load, the template overwrites this armour's race,
  weight, destruction data, pickup and putdown sounds, ground and inventory models and icons,
  equip slot, biped slots, `BIDS` and `BAMT`, keywords, description, `ARMA` list, and armour
  rating. The name, value, and enchantment stay this armour's own.
- `BIDS`: a bash with this item plays the impact set's effect for the struck surface's
  material. Without `BIDS` on a weapon or armour, the bash plays no impact. Any other bashing
  item falls back to the default object's impact set. A `BIDS` that is not an `IPDS` is cleared.
- `BAMT`: a hit blocked by this shield uses it as the struck material, else the attacker sees
  the race's `NAM4` ([melee combat](../combat/melee.md#impact-sound)).
- `RNAM` is kept and copied from the template.

On ARMO, `MODL` is a 4-byte ARMA FormID, not a path. `SkinNaked` has 25 of them. `MOD2` and
`MOD4` are the male and female world models, each with its `MO2T`/`MO4T` hashes and
`MO2S`/`MO4S` alternate textures.

A placed armour reference shows `MOD2`. It shows `MOD4` only when the reference's owner is a female
NPC; the owner is the reference's own owner, else the cell's. A faction owner or no owner gives
`MOD2`. When the chosen model is empty, the other one is used. A
model stored on the reference itself comes first. Placed armour behaves as a `MISC` item: activating
it takes it, with its count, into the actor's inventory, and it has no physics beyond the collision
in its mesh. Weapon and armor enchantment fields are on [record
decoders](item-records.md).

## ARMA

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `BOD2`/`BODT` | struct | slots this armature covers |
| `RNAM` | FormID | primary race |
| `DNAM` | 12 bytes | draw priority and weapon adjust |
| `MODL` | FormID | extra race, for example a vampire variant; repeated |
| `MOD2`/`MOD3` | zstring | male and female third-person model |
| `MOD4`/`MOD5` | zstring | male and female first-person model |

`NAM0`/`NAM1` are the male and female skin `TXST`, and `NAM2`/`NAM3` a `FLST` of skin
textures it may swap to. `MO2S` to `MO5S` are per-shape alternate textures, laid out like
`MODS`. Many ARMAs have a male model only, and both genders wear it (`StormCloakBootsAA`).
First-person models are rare: of the ARMAs for vanilla iron armor, only the torso and hands
have one. No game code reads `ONAM`, the art object.

## Skin texture

The Creation Kit wiki says the skin texture "defines the base texture for a race" and "is
not done on actual armors" (<https://ck.uesp.net/wiki/ArmorAddon>). Only the naked-skin
ARMAs set it. `NakedTorsoArgonian` uses the human `FemaleBody_1.nif`, and its `NAM1` set
`SkinBodyFemaleArgonian` gives the scales. So the wearer's set is laid over every
skin-tint shape (shader type 5) the actor draws:

- A skin ARMA uses its own set.
- A worn ARMA uses the set of the skin ARMA whose slots it shares, so gloves take the hand
  set. With no shared slot it takes the body (slot 32) set.

A `TXST` stores the subsurface map in `TX03` and the specular map in `TX07`, while the body
NIF holds them in texture slots 2 and 7. `SkinBodyFemale_1` and `FemaleBody_1.nif` name the
same files, which confirms the mapping: `TX00` to slot 0, `TX01` to 1, `TX03` to 2, `TX07`
to 7.

The swap list in `NAM2`/`NAM3` "would be used if the skinny and large versions of the NPC had a
different texture set" (<https://ck.uesp.net/wiki/ArmorAddon>). A female wearer reads the male
list when hers is empty. A list with more than one entry gives the entry
`trunc(weight * 0.0099 * count)`, where `weight` is the NPC's `NAM7` weight, 0 to 100. For
example, a list of 3 sets and a weight of 70 gives `trunc(2.079)`, entry 2.

Five vanilla skin ARMAs set a list, such as `NakedTorso` with `SkinFemaleHumanBody`. Each list
holds one `TXST`, and `SkinFemaleArgonainBody` holds the human `SkinBodyFemale_1`. Female
Argonians in the game show scales, so a one-entry list swaps nothing, and the game draws the
`NAM0`/`NAM1` set.

`DNAM`: `0x00` uint8 male priority, `0x01` uint8 female priority, `0x02` 4 bytes (xEdit:
weight-slider flags; UESP: one unknown uint32), `0x06` uint8 detection sound value, `0x07`
unused, `0x08` float32 weapon adjust.

The weapon adjust feeds the behaviour graph variable `weapAdj`, which the game writes each time it
builds the worn models ([weapon adjust](../animation/weapon-adjust.md)). It is clamp(actor weight /
100 × 0.5 + a sum, 0, 1). The sum has the weapon adjust of a worn `ARMA` once for each body slot
that both the `ARMA` and its worn `ARMO` cover. The `ARMA` of the naked skin adds nothing. Example:
weight 100 and a cuirass with 0.3 in one shared slot give 0.8.

Priority is a draw order, not a rule to hide parts. The Creation Kit wiki says priority "is
used to determine the order of the ArmorAddons. The base naked body (for all parts) is
always 0." The install confirms it. `OrcishCuirassAA` covers slots `0x114` (body, forearms,
calves) at priority 5. `OrcishBootsAA` covers `0x180` (feet, calves) at priority 10. Both
cover the calves. If the higher priority hid the other part, the boots would remove the
cuirass. The game draws both.

## OTFT

`INAM` is a packed array of FormIDs (size / 4 entries). Entries can be `ARMO` or `LVLI`;
guard outfits nest LVLI bundles. A size that is not a multiple of 4 is malformed.

## Body template

`BOD2` and `BODT` start with a uint32 slot mask: bit N is biped slot 30 + N (`SBP_30_HEAD`
to `SBP_61_FX01` in `nif.xml`). `BOD2` (8 bytes) adds a uint32 armor type. `BODT` (12
bytes) adds uint32 general flags, then armor type. An 8-byte `BODT` has only one of the two
words, so the armor type is unknown. ARMA at form version 40 writes 12-byte `BODT`. ARMO
and RACE at form version 44 write 8-byte `BOD2`.

Slot names follow the Creation Kit wiki page "Biped Object". Bits 14 to 17 are face or mouth
(44), neck (45), chest outer (46), and back (47), and bit 30 is misc FX (60).

## Equip rule

Equipping an item checks all 32 bits of its slot mask in the same way. No slot has a rule of its
own. For each set bit, every worn item that also has that bit is taken off, except the actor's
skin and race. If one of those worn items cannot be removed, the whole equip fails and nothing
changes.

An item cannot be removed when a script equipped it with the `EquipItem` "prevent removal"
argument set. A player unequip of that item fails too. A script `UnequipItem` still takes it off
and clears the lock.

Example: a script equips a cursed ring with prevent removal. The player then tries to put on a
second ring in the same slot. The equip fails, and the cursed ring stays on.
