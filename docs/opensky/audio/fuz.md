---
type: Subsystem
title: FUZE voice container in OpenSky
description: How OpenSky reads .fuz voice files and finds a voice line by name.
tags: [format, audio, voice, dialogue, xwma]
---

# FUZE voice container in OpenSky

The container layout and the naming rule are on [the Skyrim page](../../skyrim/formats/fuz.md).
No Bethesda code was used.

The audio goes to the [xWMA parser](xwm.md) and the
[WMA decoder](../decisions/audio-video-decoders.md). The lip data goes to the [LIP parser](../animation/lip.md).

A wrong magic, a cut header, or a `LIP Size` that reaches past the end or eats the audio is
an error. A version other than `1` is not supported. OpenSky widens `LIP Size` to `Int`
before it adds offsets, so a huge value cannot overflow.

When the `.fuz` is missing, OpenSky reads a loose `.xwm` and its optional `.lip` and joins them
into the same container in memory. A `.fuz` always wins over loose
files, and a loose `.xwm` wins over a loose `.wav`. A `.wav` line plays from one PCM buffer
instead of the xWMA stream.

The vanilla files were read with `openskycli audio show` and `openskycli audio voice-sweep`.
`openskycli audio voice-sweep` builds a name for every `INFO` response and compares it with the
archive listing.

Searching 75,408 names at runtime is not worth it. A line that does not resolve is reported as
a miss.
