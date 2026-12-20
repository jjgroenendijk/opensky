---
type: Engine
title: Record decoders in OpenSky
description: The rules every OpenSky record decoder follows, string and language handling, form
  list and global storage, and the coverage sweeps.
tags: [format, plugin, records, encounter-zone, collision, defaults, form-list, global]
---

# Record decoders

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/records.md).

## Decode rules

- A decoder reads every field the spec names. A field it does not read, such as one a
  mod adds, is never an error: it is counted in the decoder's `skipped` tally, so a
  real-data sweep can report it. A field whose decode fails is counted as malformed and
  reads as absent.
- A decoder throws only when a record cannot be used at all: the wrong record type, a
  missing required field, or a field too short for its required members. The caller logs
  the record and skips it.
- Count fields such as `KSIZ` (for `KWDA`) and `COCT` (for `CNTO`) never size a read. The
  real count is the field size divided by the entry size. A count that disagrees is
  recorded.

## lstring

OpenSky decodes a not localized field as UTF-8, else windows-1252, else ISO 8859-1
([string decoding](../decisions/string-decoding.md)).

After the Skyrim INI files, OpenSky takes an optional OpenSky setting for the language. A
missing or unknown value means `english`.

## FLST

A partial `LNAM` of 1 to 3 bytes is dropped. OpenSky stops on a loop and at depth 32.

## GLOB

OpenSky stores the same float plus the type, and rounds whole-number types half away from
zero on every write. It does not clamp to 16 or 32 bits, because a mod can store a larger value.

A bad `FNAM` leaves the xEdit default type, float. A missing `FLTV` gives 0.

## DOBJ

A tag from a mod that is not in the xEdit table is kept. OpenSky walks every version in load
order, skips empty slots, and replaces only a repeated tag.

## ECZN

OpenSky reads each member only when the field is long enough for it.

## MOVT

Any other `SPED` length than the two on the Skyrim page is not used, because zeros would mean
"this actor cannot move".

## Model texture hashes

OpenSky matches shapes by name, without case, and ignores the shape index.

## Coverage

Every record type in the five masters and the Creation Club plugins has a decoder: 120 types, `TES4`
included. The decoder registry maps each type to its decoder. The real-data coverage sweep walks
every group of every plugin, decodes every live record through the registry, and fails on a type
with no decoder or a decode that throws. It also fails on a decoder that keeps no skip tally, and it
pins the number of fields no decoder reads, which is 0. Every type reads every field its install
records carry. A field xEdit names but does not explain, such as `TES4 INTV` or `PACK PFOR`, is kept
as raw bytes. So are the script leftovers of older Creation Kit versions that xEdit marks unused:
`SCHR` and `QNAM` before an `INFO` `NEXT`, and `SCHR`, `SCTX`, and `QNAM` in a `QUST` log entry.

A second sweep, the field census, checks that each decoded field is set by at least one
record of the install. A field that no record sets would point at a decoder that never
reaches its bytes. 45 fields are never set, and each was checked against the raw bytes:
the field is absent, empty, or zero on every record. Examples are `WRLD MNAM` usable
dimensions, which are 0 on all 11 worldspaces, and the explodable and severable parts of
`BPTD BPND`, which no vanilla body part uses.
