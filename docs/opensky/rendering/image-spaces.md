---
type: Subsystem
title: Image space reading
description: How OpenSky reads IMGS and IMAD records and blends the image spaces of a weather.
tags: [format, plugin, rendering]
---

# Image space reading

The layout of the records and the game's rules are on
[the Skyrim page](../../skyrim/formats/image-spaces.md).

OpenSky reads `IMGS` `ENAM` in the same way as the game.

A channel of an `IMAD` whose keyframe count differs from the header is tallied.

## Resolution

For an exterior, OpenSky blends the four image spaces of `WTHR IMSP` by the time-of-day
weights the sky colors use, and then by the weight of each weather in a weather transition.

The blend is a weighted sum of each numeric field. A slot that names nothing counts as
neutral, so a weather that leaves one slot empty fades toward neutral at that time of day.
