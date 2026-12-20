---
type: Subsystem
title: HKX behavior graph objects in OpenSky
description: How OpenSky follows pointers between behavior graph objects.
tags: [format, havok, hkx, behavior, animation]
---

# HKX behavior graph objects in OpenSky

The object layouts are on [the Skyrim page](../../skyrim/formats/hkx-behavior.md). The scope and
clean-room rules are in [Havok behavior scope](../decisions/havok-behavior-scope.md). No Havok SDK
headers, no leaked or decompiled source, and no Bethesda code were used.

`openskycli hkx <key>` prints the objects of a file (see [CLI](../tools/cli.md)).

## Following pointers

OpenSky indexes the section data, the fixups, and the class of every object in one file.
Following a pointer never crashes or throws. When it fails, OpenSky records the member and a
reason: no fixup, section missing, out of bounds, negative count, or string not decodable.
Any other reason means the decoder read the wrong bytes. Local fixups are tried before
global ones, so a pointer into another section works the same way.
