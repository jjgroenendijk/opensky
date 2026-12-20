---
type: Engine
title: Unused record data in OpenSky
description: How OpenSky lists record data the game does not use, counts it as done in the gap
  report, and why it needs no list of persistent references.
tags: [format, esm, coverage]
---

# Record data the game does not use

The fields, flag bits, and enum values that the game does not use are on
[the Skyrim page](../../skyrim/formats/unused-record-data.md).

`RecordDataUnused` lists these fields with one reason each. The [gap report](../tools/gaps.md)
counts them as done, as it does for [settings the game never
uses](../scripting/gmst.md#settings-the-game-never-uses).

A field whose use is not known stays off the list, even if OpenSky does not read it.

| Reason | Examples | Source |
| --- | --- | --- |
| Record identity | `Keyword.formID`, `LeveledList.recordType` | A copy of the record header's form ID or type. Stores key each record by its header |

For the `LCTN` `LCPR`, `ACPR`, and `RCPR` lists, OpenSky finds the cell of every persistent
reference when it reads them all at load, so it needs no list.

The decoders still read every one of these fields, so the "Record types" area stays exact.
