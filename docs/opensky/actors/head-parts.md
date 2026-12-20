---
type: Subsystem
title: Head parts and colors in OpenSky
description: How OpenSky reads HDPT records and expands extra head parts.
tags: [format, plugin, actor]
---

# Head parts and colors in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/head-parts.md).

OpenSky tallies a `NAM0` outside 0 to 2 and drops its `NAM1`.

## Lookup

Head parts are indexed by `PNAM` part type. Expanding a part walks its `HNAM` extra parts
depth first. A part already seen is counted as a cycle and not visited again. An extra
part that names no `HDPT` is counted as dangling. Which colour a part takes is in the
`HDPT` section above.

On the five masters the 805 winning `HDPT` records expand without a cycle or a
dangling extra part. The widest expansion holds 3 parts.
