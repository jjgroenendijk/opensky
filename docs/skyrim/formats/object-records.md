---
type: File Format
title: Object records (MSTT, TREE, FLOR, FURN, ACTI, TACT, CONT, DOOR)
description: Layouts of the placeable base objects, with their sounds, flora, and workbench data.
tags: [format, plugin, records, furniture, door, activator]
---

# Object records

These base objects are placed in a cell by a reference. The cell and worldspace records are on
[world records](world-records.md), and shared decode rules on [record decoders](records.md).

Sources: UESP "Skyrim Mod:Mod File Format" pages `/MSTT`, `/TREE`, `/FLOR`, `/FURN`, `/ACTI`,
`/TACT`, `/CONT`, and `/DOOR` (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format>), and xEdit
`dev-4.1.6`
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/fd1e36020b2b5b6217e553dc0038983146a2e2dd/Core/wbDefinitionsTES5.pas).

## MSTT, TREE, FLOR, FURN, ACTI, TACT, CONT, DOOR

These placeable base objects share the fields that matter here:

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `FULL` | lstring | name |
| `MODL` | zstring | model path |
| `RNAM` | lstring | ACTI and FLOR: activation text |
| `KSIZ` + `KWDA` | uint32 + FormID array | keywords |
| `KNAM` | FormID | ACTI and FURN: interaction keyword, below |
| `FNAM` | uint8 | DOOR flags; bit 1 means automatic |
| `MNAM` | uint32 | FURN marker flags; bit 25 keeps the crosshair off an actor that uses it |
| `SNAM` | FormID | sound; meaning depends on the type (below) |
| `ANAM` | FormID | DOOR close sound |
| `BNAM` | FormID | DOOR loop sound |
| `VNAM` | FormID | ACTI activation sound; TACT voice type (`VTYP`) |
| `QNAM` | FormID | CONT close sound (not `ANAM`, unlike DOOR) |
| `VMAD` | struct | scripts |

`KNAM` limits who may use the object. With no `KNAM`, any actor may. With one, only an actor
that has the keyword may use the furniture, or enter or use the activator, such as a trigger
box. An actor has the keyword when its base's, its reference's, or its race's keywords hold it;
magic effect keywords do not count. A projectile has it when its spell's own keywords, or the
keywords of any of the spell's magic effects, hold it. The ammunition and the weapon are not
checked, so an arrow or bolt never has it. In
`Skyrim.esm`, 35 of the 39 `ACTI` keywords are `PlayerKeyword`, so those triggers react only to
the player. 373 `FURN` use `ActorTypeNPC`, and 6 dragon perches use `ActorTypeDragon`. The game
reads `FURN` `KNAM` from form version 37 on. `TACT` and `FLOR` `KNAM` are kept, but nothing reads
them.

- An activator's trigger gives an actor without the keyword nothing at all: no `OnTriggerEnter`
  and no `OnTriggerLeave`.
- A trap counts only contacts from an actor with the keyword, by its base and its race. Without
  it no trap contact is recorded, so no `OnTrapHitStart` or `OnTrapHit` is sent.
- A projectile's hit event on an overlapped trigger, projectile-zone, or gas-trap object needs the
  keyword. When the check fails, only the event is dropped. A solid activator that a projectile
  really hits goes through the normal impact step, which does not read `KNAM`.
- The AI's furniture searches skip furniture whose keyword the actor lacks. When the player's
  follower command points the follower at it, the follower says `REFU` to the player, and command
  mode goes on ([follower commands](../ai/follower-commands.md)). A package or a Papyrus
  `Activate` gives no line. The player's activation does nothing, with no message.

A projectile that is not a cone sends no hit event to an
overlapped trigger at all, so only a cone's hit event is checked.

ACTI record-header bit 20 means `Ignore Object Interaction`. It does not block the player. It only
skips the step that puts an NPC activator on the object's interaction point and plays the paired
action. For example, the vanilla levers have it, and the player can pull them. The FURN bit 25 is
on the [furniture](../world/furniture.md#record-flags) page. xEdit lines: ACTI 3297-3332, CONT
4492-4521, DOOR 4908-4933, FURN 5205-5260, MSTT 5409-5437, TREE 10221-10253. CONT contents are on
[item records](item-records.md).

Sound fields by meaning:

| meaning | DOOR | ACTI | CONT |
| --- | --- | --- | --- |
| activation (once, on use) | `SNAM` | `VNAM` | `SNAM` |
| close (once) | `ANAM` | none | `QNAM` |
| loop (continuous) | `BNAM` | `SNAM` | none |

TACT uses `SNAM` as its loop sound, like ACTI.

A sound FormID can name an `SNDR`, or a legacy `SOUN` whose `SDSC` points to an `SNDR`. In
`Skyrim.esm`, all 497 of these links name an `SNDR` directly. Bases with each slot: DOOR
open 92, close 86, loop 0; ACTI activation 33, loop 18; CONT open 135, close 133.

## Flora, trees, and talking activators

xEdit lines (commit `9fb0168`): TACT 3243, TREE 10152, FLOR 10186.

FLOR and TREE carry what a harvest gives:

| field | type | meaning |
| --- | --- | --- |
| `PFIG` | FormID | the item a harvest gives: an `INGR`, `ALCH`, `MISC`, or `LVLI` |
| `SNAM` | FormID | harvest sound (`SNDR`) |
| `PFPC` | 4 x uint8 | percent chance in spring, summer, fall, and winter |

A FLOR reference offers the Harvest action, like a tree. A TACT reference offers Talk.

The five masters carry 108 FLOR and 30 TACT records, and all decode. Every TACT has a voice type;
for example `TG05TalkingRock01` names `VTYP` `0001B080`. Across FLOR and TREE, 178 produce links are
set: 112 INGR, 34 MISC, 25 ALCH, and 7 LVLI. All of them resolve to a record.
`FloraSwampFungalPod01` gives `SwampFungalPod01`, and the tree stump
`TreePineForestStump02AMoraTapinella` gives `MoraTapinellaBits`.

## Workbench data

FURN `WBDT` holds the bench type and skill of a crafting station
([recipes](recipes.md#workbench-data)).

## Activator, door, furniture, flora, tree, and movable static details

Source: xEdit `dev-4.1.6` (commit `9fb0168`), `wbRecord(ACTI, ...)` and the records named below.

| Record | Field | Type | Meaning |
| --- | --- | --- | --- |
| all | `OBND` | 12 bytes | Object bounds |
| all | `MODL`, `MODT`, `MODS` | model group | See [records](records.md) |
| all | `DEST` group | destruction | See [records](records.md) |
| `ACTI`, `FURN`, `FLOR` | `PNAM` | 4 bytes | Marker color, RGBA |
| `TACT` | `PNAM` | 4 bytes | Unnamed by xEdit; read like the marker color |
| `ACTI`, `FURN`, `FLOR`, `TACT` | `FNAM` | uint16 | Flags |
| `ACTI` | `WNAM` | FormID | Water type `WATR` |
| `DOOR` | `TNAM` | FormID | Random teleport destination, a `CELL` or `WRLD`; repeated |
| `FURN` | `NAM1` | FormID | Associated spell |
| `FURN` | `ENAM`, `NAM0`, `FNMK` | uint32, 4 bytes, FormID | One marker: index, disabled entry points (2 unknown bytes, then uint16 flags), keyword |
| `FURN` | `FNPR` | 2 uint16 | Marker entry: type (0 none, 1 sit, 2 lay, 4 lean), entry point flags |
| `FURN` | `XMRK` | zstring | Marker model. The game skips it at load |
| `TREE` | `CNAM` | 12 floats | Trunk and branch flexibility, trunk, front, back, and side amplitude, front, back, and side frequency, leaf flexibility, amplitude, and frequency |
| `MSTT` | `DATA` | uint8 | Flags: 0x01 on local map, 0x02 unknown, 0x04 static. With 0x04 the movable static counts like a static for large-reference status: bound radius × scale above `fLargeRefMinSize` (512). Without it, it is never a large reference. No reader of 0x01 or 0x02 is known |
| `MSTT` | `SNAM` | FormID | Looping sound |

Entry point flags: 0x01 front, 0x02 behind, 0x04 right, 0x08 left, 0x10 up.
