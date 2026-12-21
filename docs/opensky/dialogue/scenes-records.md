---
type: Subsystem
title: Scene records in OpenSky
description: How OpenSky walks SCEN fields, reads past legacy fields, and builds the scene store.
tags: [format, plugin, dialogue, quest]
---

# Scene records

The `SCEN` layout and the game's use of it are on [the Skyrim page](../../skyrim/formats/scenes.md).

The decoder walks the fields with a small state machine. A phase or action run still open
at the end of the record is tallied as a mismatch. An actor run has no end field, so it is not.

The decoder reads past the legacy `SCHR`, `QNAM`, `SCTX`, `SCDA`, and `SCRO` fields and keeps
nothing.

## Lookup

The scene store lists the scenes of each quest through `PNAM`. A dialogue action resolves
to its `DIAL` through `DATA`, and a scene actor joins the quest alias with the same alias
ID. A scene actor whose alias the quest lacks keeps a nil alias.
