---
type: Subsystem
title: Bink movie in OpenSky
description: How OpenSky reads the Bink container and decodes its pictures and sound.
tags: [format, video, audio, bink, movie]
---

# Bink movie in OpenSky

The container layout is on [the Skyrim page](../../skyrim/formats/bink.md). No Bethesda or RAD Game
Tools code was used.

`BinkMovie` reads the container. `BinkVideoDecoder` and `BinkAudioDecoder` decode the packets
([decision](../decisions/audio-video-decoders.md)). Their formats are on the pages
[Bink picture codec](../../skyrim/formats/bink-codec.md) and
[Bink sound codec](../../skyrim/formats/bink-audio.md). The player is in [movies](movies.md).

OpenSky skips the 4 extra header bytes of revision `k`. It throws on a frame count of 0 or above
1,000,000, a side of 0 or above 32,767, a zero rate, or more than 256 audio tracks. It does not need
the largest decoded packet size of the first audio table. The reader passes the pad byte of an
odd-sized frame on as part of the video packet, and the decoder reads the sample count of an audio
packet itself.

## What is decoded

- Pictures: revisions `f`, `g`, `h`, `i`, and `k`. Revision `b` codes its blocks in another way, and
  no movie of the game uses it. It throws `BinkMovieError.unsupported`, and so does Bink 2.
- A movie with an alpha plane plays, and the plane is not shown. It has to be decoded, because the
  colour planes come after it.
- The output is YCbCr 4:2:0. Revision `k` has full-range levels; older ones have studio levels.
- Sound: both transforms, DCT and RDFT.
- A damaged packet throws, and the decoder keeps the last good picture.

OpenSky plays the track with ID 0 of `BGS_Logo.bik`.
