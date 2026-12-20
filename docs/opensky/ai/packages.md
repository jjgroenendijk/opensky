---
type: Subsystem
title: AI packages (PACK, PKID) in OpenSky
description: How OpenSky reads PACK records - section order, template links, raw fields, size
  errors, and the siege conditions.
tags: [format, plugin, ai, package, schedule, pack, pkid]
---

# AI packages (PACK, PKID)

The game's `PACK` layout and rules are on [the Skyrim page](../../skyrim/formats/packages.md).

## Sections

OpenSky reads a `PACK` in order, section by section.

## PKCU and public data

OpenSky follows the template link. It reports a missing template or a loop.

OpenSky keeps unknown kind numbers raw. An unknown type is kept as its type name and bytes.
OpenSky does not guess its value.

## Procedure tree

`PFOR` stays raw.

The decoder tells the template's data input `PNAM` from a procedure `PNAM` by position, not by
size.

## Events

`SCHR`, `SCDA`, `SCTX`, `QNAM`, and `TNAM` in the event sections stay raw.

## Errors and skipped fields

A `PKDT`, `PSDT`, `PKCU`, `PLDT`, `PTDA`, or `PDTO` of the wrong size is an error. A `PACK`
without `PKDT` or `PSDT` cannot be used and is an error.

The decoder reads the idle animations.

## Whiterun example

OpenSky evaluates both `GetKeywordDataForLocation` (606) and `GetVMQuestVariable` (629).
