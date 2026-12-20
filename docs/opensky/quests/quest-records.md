---
type: Subsystem
title: Quest records (QUST) in OpenSky
description: How OpenSky decodes QUST - dropped fields, unclosed aliases, and raw legacy log entry
  fields.
tags: [format, plugin, records, quests]
---

# Quest records

The `QUST` layout is on [the Skyrim page](../../skyrim/formats/quest-records.md).

## Decode rules

A field of the wrong size is dropped. A field that arrives with no open group is dropped.
An alias without `ALED` is kept. The log entry keeps `SCHR`, `SCTX`, and `QNAM` as raw bytes.
