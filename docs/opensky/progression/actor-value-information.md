---
type: Subsystem
title: Actor value information in OpenSky
description: How OpenSky decodes AVIF records and matches each one to an actor value number.
tags: [format, esm, progression, skills, perks, record]
---

# Actor value information in OpenSky

The record layout is on [the Skyrim page](../../skyrim/formats/actor-value-information.md).
Where UESP and xEdit disagree, OpenSky keeps both readings. OpenSky keeps the raw skill category
value too. On `AVSK`, OpenSky uses the UESP name for the second value and does not guess which
name is right. An `AVSK` that is not exactly 16 bytes is skipped, and the rest of the record
still decodes. OpenSky keeps the entry node's numbers as they are. The decoder tracks which
perk tree node is open, so it can tell the two meanings of `CNAM` apart.

## Matching a record to an actor value number

OpenSky tries these names in order against the table in
[actor values](actor-values.md):

1. The editor ID as written.
2. The editor ID without a leading `AV`. Vanilla writes `AVOneHanded`.
3. The `FULL` name, when it is inline text.

`FULL` comes last because a localized plugin stores a string ID there, not text. The match
ignores case and punctuation, so `One-Handed`, `OneHanded`, and `one handed` are one name. A
record that matches nothing, such as a new actor value from a mod, gets no number but is
still stored.

Three vanilla skills use old Oblivion words in their editor IDs and match nothing. OpenSky
maps them by hand. The mapping comes from each record's own `FULL` string in the
`Skyrim.esm` string table:

| Editor ID | `FULL` text | Index |
| --- | --- | --- |
| `AVMarksman` | Archery | 8 |
| `AVSpeechcraft` | Speech | 17 |
| `AVMysticism` | Illusion | 21 |

These aliases apply only to `AVIF` records. They do not change how condition parameters and
script functions look up actor value names.

## Errors

- A record of another type is an error.
- A broken or cut field is skipped and counted. The rest of the record still decodes.
- A node without a field that xEdit calls required is kept, with zeros, and counted.

All vanilla `AVIF` records decode with no broken fields and no incomplete nodes.
