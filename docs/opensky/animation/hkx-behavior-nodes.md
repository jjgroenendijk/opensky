---
type: Subsystem
title: HKX behavior node classes in OpenSky
description: How OpenSky decodes behavior node classes.
tags: [format, havok, hkx, behavior, animation, locomotion]
---

# HKX behavior node classes in OpenSky

The class layouts are on [the Skyrim page](../../skyrim/formats/hkx-behavior-nodes.md). The
[Havok behavior scope](../decisions/havok-behavior-scope.md) requires that the two node pages
cover every class in the vanilla player behavior files. No Havok SDK headers, no leaked or
decompiled source, and no Creation Kit or SKSE internals were used.

`openskycli hkx <key>` prints the decoded nodes of a file (see [CLI](../tools/cli.md)).

OpenSky decodes every object in the file, reachable or not, and counts decoded, skipped (no
decoder), and failed objects per class.
