---
type: Engine
title: Executable version resource
description: How OpenSky reads the game build from SkyrimSE.exe without running it.
tags: [format, pe, launcher]
---

# Executable version resource

The game's version resource layout is on [the Skyrim page](../../skyrim/formats/pe-version.md).

The game folder check shows which game build the install is. OpenSky reads only the file
headers and that one resource. It never runs or loads the executable.

OpenSky does not read the 16 bytes after the raw file offset in a section table entry.

The version resource has type 16. OpenSky takes the first name and the first language.
