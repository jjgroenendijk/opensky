---
type: Game Behaviour
title: Audio decoding and voice
description: "Which audio files the install holds: the xWMA extradata, the WAV sound effects, and the voice files."
tags: [engine, audio, xwm, wav, fuz, voice]
---

# Audio decoding and voice

Music and voice are xWMA. Every sound effect is a plain WAV file.

## xWMA

Vanilla `.xwm` files have `cbSize == 0`, so the container gives a decoder empty extradata. The
container is on the [.xwm](../formats/xwm.md) page. The install holds 269 vanilla xWMA files, each
with a `dpds` table that declares its frame count.

## WAV

Every sound effect in the install, all 5,978, is a RIFF/WAVE file of uncompressed linear PCM
([.wav](../formats/wav.md)). An effect lasts a fraction of a second. A footstep file is about 26 KB.

## Voice

A dialogue line is a [.fuz](../formats/fuz.md) file: a lip sync block followed by a complete xWMA
file. The payload is a whole `.xwm` file at an offset. Vanilla voice is mono 44.1 kHz.

The path of a voice file is built from the `INFO` and the speaker's voice type. The naming rule is
on the [.fuz](../formats/fuz.md) page.
