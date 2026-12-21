---
type: Subsystem
title: Perks (PERK) in OpenSky
description: How OpenSky decodes PERK records - the rank and tab bytes, section tracking, EPFT and
  EPFD handling, the actor value float, and error counts.
tags: [format, esm, progression, perks, conditions, record]
---

# Perks (PERK)

The game's `PERK` layout is on [the Skyrim page](../../skyrim/formats/perks.md).

OpenSky follows xEdit where they differ.

## The rank count and level bytes are not what they seem

OpenSky keeps both bytes as they are and never trusts them. The walk along `NNAM` stops at a
perk it has seen.

## Effect sections

OpenSky keeps both tab count numbers and checks neither.

## DATA and CTDA have two meanings

The decoder tracks the open section. The quest decoder does the same.

## Functions

OpenSky reads the record's own `EPFT`, so a record that disagrees still decodes as written.

## EPFD function data

OpenSky keeps `EPFD` raw until the section ends, then reads it. Data too short for its shape
stays raw. Bytes past the end of a fixed-size shape are ignored.

## The actor value is stored as a float

OpenSky rounds the float to an integer index. A value outside the int32 range becomes -1, the
"no actor value" index.

## Errors

- A record of another type is an error. Nothing else is.
- A broken field is skipped and counted. The rest still decodes, including the effects.
- A section field (`PRKC`, `EPFT`, `EPF2`, `EPF3`, `EPFD`, `PRKF`) with no open section is
  counted.
- A `CTDA` in a section with no open tab is counted.
- A section without `PRKF` at the end of the record is kept and counted.
- An effect type, entry point, function, or `EPFT` outside the known values keeps its raw
  byte.
