---
type: File Format
title: Record data the game does not use
description: The record fields, flag bits, and enum values that plugins carry and the game does
  not read while it runs, with the source for each, and how the gap report counts them.
tags: [format, esm, coverage]
---

# Record data the game does not use

A plugin record carries some data that changes nothing in play. The Creation Kit writes it for
itself, or an older version of the format needed it. `RecordDataUnused` lists these fields
with one reason each. The [gap report](../tools/gaps.md) counts them as done, as it does for
[settings the game never uses](gmst.md#settings-the-game-never-uses).

A field goes on the list only when a source says the game does not use it. A field whose use
is not known stays off the list, even if OpenSky does not read it. The same list holds flag bits
and enum values.

## Reasons

| Reason | Examples | Source |
| --- | --- | --- |
| Record identity | `Keyword.formID`, `LeveledList.recordType` | A copy of the record header's form ID or type. Stores key each record by its header |
| List count | `KSIZ`, `COCT`, `LLCT`, `TIFC`, `IDLC`, `CITC`, `QNAM` of `SMQN`, `XWCN`, the count byte of `XRMR` | The list that follows holds the data. UESP "Mod File Format/DIAL": `TIFC` "is used to preallocate memory for the topic's info list, but shouldn't be required" |
| Layout | `VMAD` version and object format, `XPPA`, the `CAMS` `DATA` size, the `WRLD` `OFST` cell offsets, the `XRMR` byte that says `LNAM` or `INAM` follows | They say how the bytes after them are laid out. UESP "Mod File Format/VMAD Field" |
| Editor only | `INFO` `NAM2` and `NAM3`, `QUST` `ANAM` and `FLTR`, `DLVW`, the `SCEN` phase editor width, `TES4` `INTV` | UESP "Mod File Format/INFO": notes and edits, "the game doesn't load this". UESP "Mod File Format/QUST": `ANAM` "is used by CK when creating a new alias", `FLTR` is the object window filter. UESP "Mod File Format/DLVW": "strictly a UI". UESP "Mod File Format/TES4": `INTV` is "used only for TagifyMasterfile command-line option of the CK". xEdit `wbDefinitionsTES5.pas`: "Editor Width" |
| Legacy | `SOUN` `FNAM` and `SNDD`, the `INFO` `DATA` dialogue tab and `SCHR`, the `DIAL` `DATA` subtype, `CELL` `LNAM`, `TES4` master `DATA`, `WATR` `MNAM`, the unused `NPC_` `AIDT` byte | UESP "Mod File Format/SOUN": "FNAM and SNDD are no longer used". UESP "Mod File Format/INFO": the dialogue tab "is presumably unused", and `SCHR` is "old scripting info"; Skyrim runs Papyrus only. UESP "Mod File Format/DIAL": the `DATA` subtype is "unused if SNAM is present". The game agrees: with an `SNAM`, the loader overwrites the `DATA` category with the one its own subtype table gives; an `SNAM` code missing from that table gets no subtype and a category read past the end of the table. UESP "Mod File Format/TES4": master `DATA` "may be vestigial". xEdit: `CELL` `LNAM` "leftover flags, they are now in XCLC", and the `AIDT` byte and `WATR` `MNAM` are unused |
| Dropped at load | The editor ID of `REFR`, `ACHR`, `INFO`, `TXST`, `IPCT`, `OTFT`, `LGTM`, `WATR`, `SOPM`, `MATO`, `GRAS`, `ASPC`, `VOLI`, `DEBR`, and `FSTP`; `OBND` on `SPEL`, `ENCH`, `DUAL`, `TXST`, `GRAS`, `ARTO`, and the leveled lists; `NPC_` `NAM5` ([actors](actors.md#npc_-details)); `OBND` on `SOUN`, `IDLM`, `ADDN`, `EXPL`, `PROJ`, `HAZD`, and `ASPC` ([object bounds](records.md#object-bounds)); the `CLMT` night-sky `MODT`; `ARMO` `RNAM`; `BAMT` on `ARMO` and `WEAP`; `BOOK` `INAM`; `MISC` `ICON`; the `SNDR` `SNAM`; `PNAM` and `FNPR` on `ACTI` and `FURN`; `LIGH` flags `0x1`, which the game sets itself, and `0x2000` ([item records](item-records.md), [lighting](lighting.md#ligh)); `SCEN` `INAM` and `VNAM`, the `NAM0` name of a `SCEN` action, and the `NAM0` name of a phase ([scenes](scenes.md#what-the-game-keeps)), `LCTN` `CNAM`, `REGN` `RCLR`; `TES4` `INCC`; the `RACE` `DATA` weights and the two bytes after its skill pairs; `INFO` flag `0x1000`; `QUST` flags `0x10` and `0x1000` and alias flag `0x800`, which the game replaces at load ([quest flags](../engine/quest-flags.md)); `CELL` `MHDT`; `REFR` `XMBO`, `XOCP`, `XMBP`, `XIS2`, `XIBS`, `XHTW`, and the fifth `XLIG` value; `WRLD` `TNAM` and `UNAM` ([placed references](placed-references.md#how-the-game-uses-the-reference-extras), [world records](world-records.md#how-the-game-uses-the-cell-extras)) | The game reads each one and then throws it away, keeps it without a reader, or uses it only to reserve memory. No rule can find a form of these types by editor ID, and none of these bound types becomes a placed object |
| No effect | `INFO` `CNAM` favour level and its flag `0x4000`; the `XLIG` end distance cap; `PACK` `PKDT` flags `0x1`, `0x10`, `0x20`, `0x100`, `0x1000`, and `0x20000000` ([packages](packages.md#flags)) | The only rule that reads them never runs ([dialogue](dialogue.md)), or the value changes nothing. The package flags are copied to the running package, and nothing reads them there |

Sources: <https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/DIAL>,
<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/INFO>,
<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/QUST>,
<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/DLVW>,
<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SOUN>,
<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/TES4>,
<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/VMAD_Field>, and xEdit
`wbDefinitionsTES5.pas`.

The decoders still read every one of these fields, so the "Record types" area stays exact.
