---
type: Engine
title: BSA archive in OpenSky
description: How OpenSky reads version 105 BSA archives.
tags: [format, archive, io, lz4]
---

# BSA archive in OpenSky

The archive layout is on [the Skyrim page](../../skyrim/formats/bsa.md). OpenSky
does not read version 104 or Fallout 4 BA2 archives.

Folder and file names follow the [string decoding](../decisions/string-decoding.md) policy.
A name in the wrong
encoding gives wrong characters, but the archive still opens. Lookups ignore case and
separators, so such a name still finds itself.

OpenSky uses the `archiveFlags` bits `0x1`, `0x2`, `0x4`, and `0x100`. It ignores `fileFlags`
and the stored name hashes, and looks up by name.

OpenSky reads the LZ4 frame itself, from the public LZ4 [Block format][lz4-block] and
[Frame format][lz4-frame] specifications. Independent blocks (`FLG` bit 5 set) go to
Apple's `COMPRESSION_LZ4_RAW`. Linked blocks use OpenSky's own Swift decoder, because a
match may reach back into an earlier block. The xxHash checksums are skipped. The output
size is checked against the decompressed size instead.

[lz4-block]: https://github.com/lz4/lz4/blob/dev/doc/lz4_Block_format.md
[lz4-frame]: https://github.com/lz4/lz4/blob/dev/doc/lz4_Frame_format.md
