---
type: Engine
title: Object records (MSTT, TREE, FLOR, FURN, ACTI, TACT, CONT, DOOR)
description: How OpenSky uses the keyword check and the talk action of the placeable base objects.
tags: [format, plugin, records, furniture, door, activator]
---

# Object records

The layouts are on [the Skyrim page](../../skyrim/formats/object-records.md).

## MSTT, TREE, FLOR, FURN, ACTI, TACT, CONT, DOOR

OpenSky applies all of the `KNAM` keyword rules.

## Flora, trees, and talking activators

A TACT reference offers Talk. Its use key raises the talk event with the reference as speaker
and the TACT `VNAM` voice type. The dialogue runtime decides what happens next.

The decoders read every FLOR and TACT record of the five masters, and every produce link of
FLOR and TREE resolves to a record OpenSky decodes.
