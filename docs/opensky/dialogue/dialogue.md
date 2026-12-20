---
type: Subsystem
title: Dialogue records in OpenSky
description: How OpenSky decodes DIAL, INFO, and VTYP records.
tags: [format, plugin, dialogue, dial, info, vtyp, npc, localization]
---

# Dialogue records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/dialogue.md).

OpenSky keeps the uint16 of `DIAL DATA` as a legacy subtype. It uses `SNAM` as the real
subtype. Every `DIAL` on the install has an `SNAM`, so OpenSky also takes the category from the
subtype. OpenSky keeps unknown category values. It never trusts `TIFC` over the real children.

OpenSky turns both the `DATA` and the `ENAM` reset time of an `INFO` into reset hours.

OpenSky needs to track the open response, because `SNAM` also appears at the `INFO` level with
another meaning. A response field with no open response is counted and ignored.

`Skyrim.esm` also has old script fields that xEdit marks unused: `SCHR` and `QNAM`, closed by
an empty `NEXT`. OpenSky keeps each run as one raw legacy script block.

## Errors

Unknown fields, fields of the wrong size, and response fields with no response are counted.
They do not throw away a usable record. Only a wrong record type or a broken field container
is an error.

All five vanilla masters decode with no record errors.
