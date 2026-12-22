---
type: Subsystem
title: Lip animation reading
description: How OpenSky decodes a .lip block, samples its grid, and applies the slots to a head.
tags: [format, audio, voice, dialogue, facefx, animation]
---

# Lip animation reading

The layout of the file and the meaning of the slots are on
[the Skyrim page](../../skyrim/formats/lip.md).

## Decoding

OpenSky reads the body as zero-run compressed bytes instead of tokens. A count that runs past
the declared size, a run cut off at the end, or a body shorter than the declared size is an
error.

The active curve count of the header is kept, not checked. Nothing needs it.

## Sampling

Playback shows one row at a time, 30 rows per second, with no blend between rows. It holds the last
row past the end of the grid.

## Slots

OpenSky matches TRI target names without case, because a few TRI files spell a name
differently. A TRI without a target leaves that slot unused.

A creature grid drives no morph. Each frame sets the
[graph variables](../../skyrim/formats/lip.md#creature-slots) that the speaker's race names.
`CreatureLipTrack` runs on the animation clock from the start of the line, so it does not follow the
sound as a humanoid face does. The end of the line sets the variables to 0.

Morph weights are clamped to 0 to 1. The head angles keep their sign and turn the neck and
head on top of the clip and of [head tracking](head-tracking.md).
