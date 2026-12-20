---
type: Subsystem
title: Speed data in OpenSky
description: How OpenSky finds the speed data project of an actor from the name of its behaviour
  file.
tags: [animation, behavior]
---

# Speed data

The file layout and the lookup rules of the speed sampler are on [the Skyrim page](../../skyrim/formats/speed-data.md).

OpenSky matches a project by its file name in lower case, without folder or extension, so
`defaultmale.hkx` finds `DefaultMale.spd`.
