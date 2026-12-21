---
type: Subsystem
title: Skyrim save (.ess) in OpenSky
description: How OpenSky reads, imports, and writes Skyrim saves.
tags: [format, save, ess, lz4]
---

# Skyrim save (.ess) in OpenSky

The save layout is on [the Skyrim page](../../skyrim/formats/ess.md).

OpenSky reads a `.ess` file and imports what it can into its own save
format ([ESS import](ess-import.md)). It also writes one from a session
([ESS export](ess-export.md)). A save holds the user's game data, so no save, part
of a save, or save screenshot is ever committed. Tests build saves in code.

OpenSky counts a ref id of kind 3 and maps nothing.

OpenSky reads an LZ4 body with the Compression framework's raw-block mode. A body over 1 GiB is
refused before decompression. It reads form versions 57 to 79.

The load list reads only the header and the screenshot, so listing a folder never
decompresses a body.

## File location table

The writer writes offsets on the base of an uncompressed file.

The reader still does not trust it: global data table 1 starts right after the location
table, so the base is `globalDataTable1Offset` minus that position. Every other offset is
moved by the same base, then checked: each section must start at or after the one before it
and inside the body. A table that fails the check stops the read with a typed error, never
a crash. The file keeps both the derived base and the expected one, so a real-data run can
show whether they agree.

OpenSky reads table 3 by position, up to the form id array, and ignores its count.

## Global data tables

OpenSky decodes the types the import uses and keeps the others as bytes.

## Confirmed on real data

The reference game's saves are on the development machine
([environment](../tools/environment.md)). `openskycli ess show` reads one, and what the saves
confirm is on [the Skyrim page](../../skyrim/formats/ess.md#confirmed-on-real-data). `make test
PLAN=RealData` with `OPENSKY_SKYRIM_SAVES` set runs `ESSRealDataTests`, which decodes every save
in the folder and imports the newest.
