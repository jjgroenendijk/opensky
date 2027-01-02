---
type: Decision
title: Own decoders for music, voices, and movies
description: Why OpenSky decodes Windows Media Audio 2 and Bink 1 in Swift instead of linking FFmpeg,
  where the number tables come from, and how the output was checked.
tags: [decision, audio, video, wma, bink, licensing]
---

# Own decoders for music, voices, and movies

The game's music and voices are Windows Media Audio 2 in `.xwm` files. Its startup movie is a Bink 1
file. Apple's frameworks decode neither.

## Decision

- `OpenSkyFormatsAudio` holds a decoder for each codec, in Swift: `WMAStreamDecoder`,
  `BinkVideoDecoder`, and `BinkAudioDecoder`. They take packets as `Data` and give samples or
  pictures. They read no file and keep no thread.
- Their transforms use Apple's Accelerate framework. There is no other dependency.
- A damaged packet throws `WMAError` or `BinkMovieError`. Every read checks its bounds.
- `WMADecoder` in `OpenSkyAudio` joins the WMA decoder to the audio engine.

## Why not FFmpeg

OpenSky linked a small build of FFmpeg before. It decoded well, but:

- it needed a download, a C build, and three libraries in the app, on each platform;
- its licence, the LGPL, asks that a user can replace the library. An iPhone app is signed as a
  whole, so its user cannot;
- a C library runs where Swift's memory checks stop, on files that a mod can change.

## Where the knowledge comes from

The pages [Windows Media Audio 2](../../skyrim/formats/wma.md),
[Bink picture codec](../../skyrim/formats/bink-codec.md), and
[Bink sound codec](../../skyrim/formats/bink-audio.md) describe the formats and name their sources.
The decoders were written from those pages. They contain no FFmpeg code.

The codecs need number tables that no formula gives, such as prefix codes. The two kinds:

| Tables | Source |
| --- | --- |
| Bink scan order, the bits of the Bink prefix codes, the edges of the critical bands, windows, and noise | computed, or public facts about hearing |
| WMA prefix codes, run counts, and three band rows; Bink code lengths, run paths, and quantisers | the values in FFmpeg 9.0.2 |

The numbers of the second row are part of the formats: a decoder with other numbers does not work. A
search found no publication of them with a clear origin of its own. Other open decoders hold the
same numbers.

OpenSky ships these numbers under its own licence. The reasoning: a number that a format dictates is
a fact and not someone's expression, and EU law lets a program be studied for interoperability.
`[WARNING]` No lawyer has checked this.

## How it was checked

Each check decoded the same packets with FFmpeg 9.0.2 and with these decoders:

| Input | Result |
| --- | --- |
| all 269 music files, 5.8 hours | same sample count, largest difference $4.8 \times 10^{-7}$ |
| 1886 voice lines, 2 hours | same sample count, largest difference $4.2 \times 10^{-7}$ |
| the 166 pictures of `BGS_Logo.bik` | the same bytes |
| 27,480 generated pictures, in revisions `f` to `i` and `k`, in many sizes, with and without alpha | the same bytes |
| generated sound in both transforms, at five rates, mono and stereo | equal within float rounding |

The unit tests hold some of the generated packets with their expected result, so the checks go on
without FFmpeg. About 400,000 damaged WMA packets and several thousand damaged Bink packets gave an
error or normal output, and no crash.

Decoding all 269 music files takes 21 s of processor time on an M1, and FFmpeg takes 9 s. That is
about 0.1% of one core for one stream. A 1080p movie picture takes about 9 ms.

## What is not supported

- Bink 1 revision `b`, and Bink 2. Opening such a movie gives an error that names the revision.
- WMA 2 streams that use line spectral exponents, WMA Pro, and WMA Lossless. No `.xwm` file of the
  game uses them.
