---
type: Subsystem
title: RIFF/WAVE sound effects in OpenSky
description: How OpenSky reads linear PCM .wav files, mixes sounds to mono for 3D, and loads each
  effect into one buffer.
tags: [format, audio, wave, riff, pcm]
---

# RIFF/WAVE container (.wav)

The `.wav` layout is on [the Skyrim page](../../skyrim/formats/wav.md).

OpenSky only turns stored integers into floats.

A longer `fmt` chunk is read for its first 16 bytes. The rest is skipped. Other chunks are
skipped by their size plus the even-byte pad.

For sound at a position in the world, OpenSky mixes all channels to mono.
`AVAudioEnvironmentNode` places only mono sounds in 3D. It plays stereo flat. Streamed
`.xwm` sources follow the same rule (see [audio](audio.md)).

## Which formats OpenSky reads

OpenSky reads linear PCM at 8 or 16 bits. It rejects every other format tag and width. So a
mod file in another format is reported, not played as noise.

If the RIFF size is larger than the file, OpenSky reads up to the end of the file.

## Buffers, not streaming

A `.wav` is read whole into one `AVAudioPCMBuffer` and played once. OpenSky picks the path from
the RIFF form type at byte 8: `WAVE` uses a buffer, `XWMA` streams.
