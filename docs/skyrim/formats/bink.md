---
type: File Format
title: Bink movie (.bik)
description: Layout of the Bink 1 movie container Skyrim SE plays from Data/Video - the header,
  the audio track tables, the frame index, and the packets of one frame.
tags: [format, video, audio, bink, movie]
---

# Bink movie (.bik)

Skyrim SE plays its few movies, such as the startup logo `BGS_Logo.bik`, from Bink 1 files
in `Data\Video`. A `.bik` file is a container: a header, tables for the audio tracks, a frame
index, and then the frames.

## References

- MultimediaWiki, [Bink Container](https://wiki.multimedia.cx/index.php/Bink_Container),
  written from Mike Melanson's description of the format.
- FFmpeg 9.0.2 `libavformat/bink.c` (LGPL), read as documentation for the field order and for
  what the decoders expect as private data.
- The vanilla `BGS_Logo.bik`.

All integers are little-endian.

## Header

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Tag: `BIK` and a revision letter, such as `BIKi`. `KB2` starts a Bink 2 file |
| 4 | 4 | File size minus 8 |
| 8 | 4 | Frame count |
| 12 | 4 | Largest frame size in bytes |
| 16 | 4 | Frame count again |
| 20 | 4 | Width |
| 24 | 4 | Height |
| 28 | 4 | Frame rate numerator |
| 32 | 4 | Frame rate denominator |
| 36 | 4 | Video flags |
| 40 | 4 | Audio track count |

Revision `k` adds 4 more bytes here. Their meaning is not published.

## Audio tracks

Three tables follow, each with one entry per track, in this order:

1. A 4-byte largest decoded packet size.
2. A 2-byte sample rate, then a 2-byte flags word. Bit 13 means stereo; bit 12 means the DCT
   codec, else the RDFT one.
3. A 4-byte track ID.

## Frame index

The index holds one 4-byte entry per frame and one more entry: the end of the last frame.
Bit 0 of an entry marks a keyframe; the rest is the frame's offset in the file. A frame runs
from its offset to the next entry's offset. Offsets are even, so a frame of odd size ends with
one pad byte.

## Frame packets

Each frame holds one audio packet per track, in track order, and then the video packet:

- An audio packet is a 4-byte size and that many bytes. The packet starts with a 4-byte
  sample count, so a packet under 4 bytes holds no sound.
- The video packet is the rest of the frame.

## Confirmed on the install

`BGS_Logo.bik` is `BIKi`, 166 frames of 1920 x 1080 at 24000/1001 frames per second, with
video flags 0. It has two audio tracks, both 48 kHz stereo DCT (flags `0x7000`), with IDs 1 and
0 in that order. Every frame frames cleanly and decodes in libavcodec.

The game never picks a track or mixes two, so the Bink library's default plays. Both tracks of
`BGS_Logo.bik` decode to the same samples, so either one sounds the same.
