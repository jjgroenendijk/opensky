---
type: Subsystem
title: Placed references in OpenSky
description: How OpenSky reads placed references - linked reference keywords, lock levels, ACHR
  fields, attached children, room lighting, and the map marker index.
tags: [format, plugin, records, reference, trigger]
---

# Placed references

The `REFR` layout and the game's rules for placed references are on
[the Skyrim page](../../skyrim/formats/placed-references.md).

## XLKR: linked references

OpenSky reads the first slot of an 8-byte form as a keyword.

## Rooms and portals

How OpenSky uses them is on the [room and portal culling](../rendering/room-portal-culling.md)
page.

## Locks, enable parents, and map markers

The decoder keeps the lock level number. Shorter `XLOC` fields from 4 bytes up decode what
they hold.

## Other REFR and ACHR fields

OpenSky reads past `SCHR`, `SCTX`, `SCDA`, `QNAM`, and `SCRO`.

`ACHR` also carries `XLKR`, `XOWN`, `XRNK`, `XCNT`, `XRDS`, and `XEMI`, which the `REFR`
decode reads itself. On an `ACHR` they go into the same details.

## Room lighting

OpenSky's choices: a newly loaded interior starts in its camera room with no blend. The light
direction blends as a vector and is normalised again. When only one side has fog, the fog
switches at the middle of the blend.

## Map marker index

The map marker index walks the persistent children of each worldspace and keeps every
`REFR` with `XMRK`. A later plugin's copy of a marker replaces the earlier one.
