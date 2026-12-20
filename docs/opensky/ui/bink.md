---
type: Subsystem
title: Bink movie in OpenSky
description: How OpenSky reads the Bink container and decodes it with libavcodec.
tags: [format, video, audio, bink, movie]
---

# Bink movie in OpenSky

The container layout is on [the Skyrim page](../../skyrim/formats/bink.md). No Bethesda or RAD
Game Tools code was used.

OpenSky reads the container itself and hands each packet to
libavcodec, which holds the Bink video and audio decoders
([ffmpeg decision](../decisions/ffmpeg-audio.md)). The player is in [movies](movies.md).
OpenSky does not link `libavformat`. The vanilla `BGS_Logo.bik` is read by `BinkMovie` and decoded
by the movie player.

OpenSky skips the 4 extra header bytes of revision `k`. It throws on a
frame count of 0 or above 1,000,000, a side of 0 or above 32,767, a zero rate, or more than
256 audio tracks. It does not need the largest decoded packet size of the first audio table. The
reader passes the pad byte of an odd-sized frame on as part of the video packet, and the decoder
reads the sample count of an audio packet itself.

## Decoder setup

libavcodec needs the container fields as codec parameters:

- Video (`AV_CODEC_ID_BINKVIDEO`): `codec_tag` is the 4-byte tag, the private data is the
  4-byte video flags, and width and height come from the header. The decoder gives YUV 4:2:0,
  or 4:2:0 with alpha. Revision `k` gives full-range levels; older ones give studio levels.
- Audio (`AV_CODEC_ID_BINKAUDIO_DCT` or `_RDFT`): the sample rate and channel count come from the
  track table, and the private data is the 4-byte tag, because the decoder reads the revision
  letter from it.

OpenSky plays the track with ID 0 of `BGS_Logo.bik`.
