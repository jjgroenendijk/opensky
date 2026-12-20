---
type: Engine
title: ESM/ESP plugin container in OpenSky
description: How OpenSky walks plugin files, decompresses records, and saves a FormID index.
tags: [format, plugin, esm, esp, records, io, zlib]
---

# ESM/ESP plugin container in OpenSky

The container layout is on [the Skyrim page](../../skyrim/formats/esm.md).

## Reading

OpenSky does not read Oblivion's 20-byte record headers. It uses the flags `0x1`, `0x20`, `0x80`,
`0x200`, `0x1000`, and `0x40000`.

Apple's `COMPRESSION_ZLIB` reads raw deflate only. So OpenSky checks
and removes the 2-byte zlib header first. It does not check the Adler-32 checksum at the
end. It checks the output size instead. A decompressed size above 256 MB is rejected.

OpenSky walks groups by size only and never trusts a label to steer the walk, because the
Creation Kit "ignore" flag can damage label bytes.

OpenSky places each persistent `REFR` and `ACHR` of a worldspace in the grid cell its position
falls in. It tells the persistent cell from the real (0, 0) cell by where the `CELL` sits:
directly in the type 1 group. It does not rely on header flag `0x400`.

OpenSky joins an `XXXX` field and the field after it, and never shows the `XXXX` field to
callers.

## Safety

OpenSky memory-maps the file and reads only the headers it needs. Record data is read and
decompressed only when asked for. Every child must lie inside its parent. A size out of
range, a cut header, or a bad `XXXX` field is an error, never a crash. Every header is 24
bytes and the walk moves at least that far each step, so the walk always ends.

The record indexes still touch nearly every page of the file. So opening a plugin also asks
the kernel to read the whole file ahead in the background. Without that, the first walk after
the page cache is cleared reads the pages one by one, about 2 s slower on an external disk.
The `loading.pluginReadAhead` setting turns the hint off.

## Saved FormID index

The FormID index of a plugin maps each FormID to the offset of its record header, and to the
`CELL` and `WRLD` that hold it. OpenSky can save it in the asset cache, so a later session
skips the walk ([asset cache](asset-cache.md#saved-formid-indexes)). This is an
OpenSky file, not a game format. All numbers are little-endian `UInt32`:

| Offset | Value |
| --- | --- |
| 0 | Magic `OSRI` |
| 4 | Version, now 1 |
| 8 | Entry count |
| 12 | Entries, 16 bytes each: FormID, record offset, cell FormID, world FormID |

Entries are sorted by FormID. A cell or world FormID of 0 means none. A copy is refused, and
the plugin walked again, when the magic or version differs, the size does not match the
count, the entries are out of order, or an offset lies past the end of the plugin.
