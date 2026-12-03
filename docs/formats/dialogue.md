---
type: File Format
title: Dialogue records (DIAL, INFO, VTYP)
description: Dialogue topics, response records, voice types, and the NPC voice link.
tags: [format, plugin, dialogue, dial, info, vtyp, npc, localization]
---

# Dialogue records (DIAL, INFO, VTYP)

- `DIAL`: a dialogue topic, for example a greeting or a question the player can ask.
- `INFO`: one possible answer to a topic, with its conditions and spoken lines.
- `VTYP`: a voice type, for example `MaleNord`. It names the folder of voice files.

See [dialogue runtime](../engine/dialogue.md) for topic choice and conditions,
[conditions](conditions.md) for `CTDA`, and [actor records](actors.md)
for templates.

## Sources

UESP [DIAL](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/DIAL),
[INFO](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/INFO),
[VTYP](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/VTYP), and
[NPC_](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/NPC_). Checked against xEdit
dev-4.1.6 `Core/wbDefinitionsTES5.pas`: `wbRecord(DIAL, ...)` near line 4754,
`wbRecord(VTYP, ...)` near line 6295, `wbRecord(INFO, ...)` near line 7796, and `NPC_ VTCK`
near line 8425.

The sources disagree in two places:

- UESP shows the last two bytes of `DIAL DATA` as a subtype byte and an unused byte. xEdit
  reads them as one uint16 subtype. OpenSky keeps the uint16 as a legacy subtype. It uses
  `SNAM` as the real subtype. Both sources say the subtype numbers changed, and that the
  official tools write `SNAM` after `DATA` to override them.
- `INFO NAM1` is an `ilstring`, not a `dlstring`. UESP says ILSTRINGS holds spoken lines,
  and DLSTRINGS holds books and journal text. A vanilla `NAM1` ID resolves in
  `skyrim_english.ilstrings` and not in the DLSTRINGS table. See
  [string tables](strings.md).

## DIAL

A `DIAL` record is followed directly by a group of type 7. Its label is the `DIAL` FormID.
Its direct children are the `INFO` records, in order.

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `FULL` | lstring | Topic text the player sees |
| `PNAM` | float32 | Priority |
| `BNAM` | FormID | Owning branch (`DLBR`) |
| `QNAM` | FormID | Owning quest (`QUST`) |
| `DATA` | 4 bytes | uint8 "do all before repeating", uint8 category, uint16 legacy subtype |
| `SNAM` | char[4] | Subtype, for example `HELO` or `CUST` |
| `TIFC` | uint32 | Count of `INFO` children |

Categories 0 to 7: player, favor, scene, combat, favors, detection, service,
miscellaneous. OpenSky keeps unknown values. It never trusts `TIFC` over the real children.

When a topic has an `SNAM`, the game does not use the category byte of `DATA`. It takes the
category from the subtype, through a fixed table of 103 subtypes:

| Category | Subtypes |
| --- | --- |
| 0 player | `CUST`, force greet, rumors |
| 1 favor | The favor dialogue custom code `FVDL`, then intimidate, flatter, bribe, ask gift, gift, ask favor, favor, show relationships, follow, reject |
| 2 scene | `SCEN` only |
| 3 combat | Attack to the end of the voice power lines |
| 4 favors | Show, agree, refuse, exit favor state, moral refusal, and the six flying mount codes |
| 5 detection | Alert idle to detect friend die |
| 6 service | Service refusal to training exit |
| 7 miscellaneous | Observe combat to leave water breath, with hello, idle, and shared info |

The category of a subtype is the tab in its setting name, below: `HELO` is
`sTopicSubtypeTextMiscellaneousHello`, so it is in category 7. The six flying mount codes have no
setting. A subtype outside the table gives the topic no subtype and no usable category. Every
`DIAL` on the install has an `SNAM`, so OpenSky also takes the category from the subtype.

The game keeps `PNAM` as a whole number: a value above 100 becomes 255, a value from 1 to 100
loses its fraction, and a value below 1 becomes 0.

Each subtype has a name in a string setting, `sTopicSubtypeText` plus the tab and the name: `HELO`
is `sTopicSubtypeTextMiscellaneousHello`, and `CUST` is `sTopicSubtypeTextPlayerDialogueCustom`. The
tabs are `PlayerDialogue`, `FavorDialogue`, `SceneDialogue`, `Combat`, `Favors`, `Detection`,
`Service`, and `Miscellaneous`. The code to name list is UESP's `SNAM` table; its 97 names match the
97 settings one to one, with three `Custom` codes (`CUST`, `FVDL`, `SCEN`) on three tabs. The six
Dragonborn flying-mount codes, such as `FMAT`, have no setting.

## INFO

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `VMAD` | struct | Scripts and result fragments. See [VMAD](vmad.md) |
| `DATA` or `ENAM` | struct | Flags and reset time, below |
| `TPIC` | FormID | Previous topic |
| `PNAM` | FormID | Previous `INFO` |
| `CNAM` | uint8 | Favor level: none, small, medium, large |
| `TCLT` | FormID | A follow-up topic. Repeats |
| `DNAM` | FormID | Shared `INFO` whose responses replace this one's |
| `CTDA`, `CIS1`, `CIS2`, `CITC` | conditions | Conditions |
| `RNAM` | lstring | Player prompt that replaces the topic text |
| `ANAM` | FormID | Speaker (`NPC_`) |
| `TWAT` | FormID | Walk-away topic (`DIAL`) |
| `ONAM` | FormID | Audio output override |

`DATA` is the old shape: uint16 dialogue tab, uint16 flags, float32 reset days. `ENAM` is the
current shape: uint16 flags and a uint16 where 0...65535 maps to 0...24 reset hours.
OpenSky turns both into reset hours. The game ignores the dialogue tab. It stores the `DATA` reset
as days times 65535 in the same 16 bits, so 1.0 day or more wraps round.

`CNAM` is a favour level, 0 to 3, and flag `0x4000` "spends favor points" goes with it. Neither
changes anything in play: the only rule that reads them is never run. Two `Skyrim.esm` responses
set level 2; the rest set 0.

Flag bits 0 to 14 (xEdit): goodbye, random, say once, requires player activation, info
refusal, random end, invisible continue, walk away, walk away invisible in menu, force
subtitle, can move while greeting, no LIP file, requires post-processing, audio output
override, spends favor points.

### Responses

An `INFO` has zero or more responses. A response is a line of speech. `TRDT` starts a
response. `NAM1`, `NAM2`, `NAM3`, `SNAM`, and `LNAM` belong to the open response until the
next `TRDT` or the end of the record. OpenSky needs to track the open response, because
`SNAM` also appears at the `INFO` level with another meaning. A response field with no open
response is counted and ignored.

| `TRDT` offset | Type | Meaning |
| --- | --- | --- |
| 0x00 | uint32 | Emotion: neutral, anger, disgust, fear, sad, happy, surprise, puzzled |
| 0x04 | uint32 | Emotion value, 0 to 100 |
| 0x08 | 4 bytes | Unused |
| 0x0C | uint8 + 3 unused | Response number |
| 0x10 | FormID | Sound (`SNDR`). May be null |
| 0x14 | uint8 + 3 unused | Use emotion animation |

`NAM1` is the subtitle (in ILSTRINGS). `NAM2` is actor notes. `NAM3` is edits. `SNAM` and
`LNAM` are the speaker and listener idle animations (`IDLE`).

## VTYP and the NPC voice

`VTYP` has an `EDID` and a one-byte `DNAM` of flags: `0x01` allow default dialogue, `0x02`
female. The game never reads either flag while it runs; they serve the editor. The editor ID
is the name of the voice file folder.

`NPC_ VTCK` is a `VTYP` FormID. It belongs to the "use traits" template group, with gender,
race, skin, and head parts. So a template NPC can supply it. See
[actor records](actors.md).

## Errors

Unknown fields, fields of the wrong size, and response fields with no response are counted.
They do not throw away a usable record. Only a wrong record type or a broken field container
is an error.

## Vanilla counts

All five vanilla masters decode with no record errors.

| Plugin | DIAL | INFO | VTYP |
| --- | ---: | ---: | ---: |
| Skyrim.esm | 15037 | 31465 | 143 |
| Update.esm | 90 | 139 | 0 |
| Dawnguard.esm | 2038 | 3457 | 21 |
| HearthFires.esm | 482 | 1706 | 0 |
| Dragonborn.esm | 2197 | 4421 | 19 |

`Skyrim.esm` also has old script fields that xEdit marks unused: `SCHR` and `QNAM`, closed by
an empty `NEXT`. OpenSky keeps each run as one raw legacy script block.

## DLBR and DLVW

Source: xEdit `dev-4.1.6` (commit `9fb0168`). A dialogue branch groups the topics of a conversation.
A dialogue view is the Creation Kit's layout of branches; the game does not need it.

| Record | Field | Type | Meaning |
| --- | --- | --- | --- |
| `DLBR` | `QNAM` | FormID | Owner `QUST` |
| `DLBR` | `TNAM` | uint32 | Category: 0 player, 1 command. No reader in the game is known |
| `DLBR` | `DNAM` | uint32 | Flags: 0x01 top level, 0x02 blocking, 0x04 exclusive. Missing: 0x01 |
| `DLBR` | `SNAM` | FormID | Starting `DIAL` |
| `DLVW` | `QNAM` | FormID | Owner `QUST` |
| `DLVW` | `BNAM` | FormID | A `DLBR`; repeated |
| `DLVW` | `TNAM` | FormID | A `DIAL`; repeated |
| `DLVW` | `ENAM` | uint32 | Topic type |
| `DLVW` | `DNAM` | uint8 | Nonzero: show all text |

When the player talks again to a speaker whose normal greeting pick is the response its last
conversation opened with, and that speaker's timer has not run out, the game opens the menu on that
response's topic without saying the line again. Info flag `0x40`, "invisible continue", moves the
conversation on to the linked topic's line without showing the menu, and stops a branch greeting
from resuming. The rules and timers are in [dialogue, talking
again](../engine/dialogue.md#talking-again).
