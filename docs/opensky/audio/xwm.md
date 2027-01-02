---
type: Subsystem
title: xWMA container in OpenSky
description: How OpenSky parses the xWMA framing, which formats it supports, and which dpds errors
  it raises.
tags: [format, audio, xwma, riff]
---

# xWMA container (.xwm)

The `.xwm` layout and the vanilla census are on [the Skyrim page](../../skyrim/formats/xwm.md).

The container parser only reads the framing. A separate WMA decoder turns the packets into
sound (see [audio](audio.md)).

## `fmt` chunk: WAVEFORMATEX, 18 bytes

OpenSky reads only `wFormatTag == 0x0161`. `0x0162` (WMA Pro) and `0x0163` (WMA Lossless) are
recognized but not supported.

The container parser passes the extra data on as it is. Without any, the
[WMA decoder](../../skyrim/formats/wma.md) uses the flags that every xWMA file means.

## `dpds` chunk: packet table

- A `dpds` size that is not a multiple of 4 is an error.
- A second `dpds` chunk is an error, because two tables cannot both describe one payload.
- A missing `dpds` is allowed. The file has no stated duration but still plays.
- A `dpds` count that does not match the packet count is allowed and reported.

## `data` chunk: packets

The parser passes a short last packet on, and the decoder refuses it with an error. An empty `data`
chunk is an error.

## Vanilla files

`openskycli audio sweep` reads every `.xwm` in the archives, one file at a time, and prints
only counts.
