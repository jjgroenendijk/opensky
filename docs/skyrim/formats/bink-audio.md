---
type: File Format
title: Bink 1 sound stream
description: The sound packets of a Bink 1 movie - the block layout, the coefficient groups,
  and the DCT and RDFT transforms.
tags: [format, audio, bink, codec]
---

# Bink 1 sound stream

The container is on the [Bink movie](bink.md) page, and the picture packets are on the
[Bink picture](bink-codec.md) page.

## References

- FFmpeg 9.0.2 (LGPL): the `libavcodec` files `binkaudio.c` and `wma_freqs.c`.

## Setup

There are two forms: **RDFT** and **DCT**; the track flags of the container select the form. Bits
are read least significant first, as in video. `R` = sample rate, `C` = channels. RDFT allows 1 or
2 channels, DCT 1 to 6.

Base length: 512 if R < 22050; 1024 if R < 44100; otherwise 2048.

| Item | RDFT | DCT |
|---|---|---|
| Transform length `N` | base x C (C = 1 or 2) | base |
| Rate for bands `R'` | R x C | R |
| Coded channels per block | 1 (samples already interleaved) | 2 at a time |
| Scale `root` | 2 / (sqrt(N) x 32768) | sqrt(N) / 32768 |

- Overlap length `V` = N / 16.
- Half rate `F` = (R' + 1) / 2, rounded down.
- Number of bands `B`: the smallest B from 1 to 24 for which F <= criticalFrequencies[B - 1]; 25
  if there is none. (Index from 0.)
- Band edges: edge 0 = 2. Edge i, for i = 1 to B - 1, = criticalFrequencies[i - 1] x N / F,
  rounded down, then made even by clearing bit 0. Edge B = N.
- Step table, q = 0 to 95: e^(q x 0.15289164787221953823) x root. 32-bit floats. This is
  10^(0.0664 q) x root.

## Packet

1. Error if the packet is smaller than 4 bytes.
2. The first 32 bits are the decoded size in **bytes of 16-bit samples, all channels**. FFmpeg
   skips it in the decoder; its container reader uses it only for time stamps (size / (2 x C)
   samples). It does not cut the output with it.
3. Blocks follow until the packet has no bits left. After each block, skip to the next multiple of
   32 bits from the packet start.

State (overlap, first-block mark) is kept between packets.

## One block

- DCT only: skip 2 bits, once per block, not per channel.
- Then, for each coded channel in turn, all of the following:

1. Error if fewer than 58 bits remain. Read two numbers, for coefficients 0 and 1. Each has 29
   bits: 5 bits `p`, then 23 bits `m`, then 1 sign bit (1 = negative). Number = m x 2^(p - 23).
   Multiply it by `root`.
2. Error if fewer than 8 x B bits remain. Read B bytes. Step of band n = step table at the smaller
   of the byte and 95.
3. Coefficients 2 to N - 1, in groups. Start at i = 2. While i < N:
   - Read 1 bit. If 0, the group has 8 coefficients. If 1, read 4 bits; the group has n x 8
     coefficients.
   - Cut the group at N.
   - Read 4 bits: the width `w`.
   - w = 0: all coefficients of the group are 0. No more bits.
   - Otherwise each coefficient reads w bits. If not 0, a sign bit follows directly (1 =
     negative). Coefficient = ± number x step of its band.
4. Band of coefficient i: the band n with edge n <= i < edge n + 1. Groups and bands are
   independent. A band can change inside a group.

(Only when two edges are equal, at rates far above 96 kHz, does FFmpeg behave in another way.
Ignore it.)

## Inverse DCT (DCT form)

Input X[0] to X[N-1], after the scaling above. For n = 0 to N - 1:

out[n] = (2 / N) x ( X[0] + sum over k = 1..N-1 of X[k] x cos( pi x k x (2n + 1) / (2N) ) )

X[0] is not halved. Checked against the installed FFmpeg library, N = 512, random input: largest
difference 1e-7 at a peak of 0.06.

## Inverse RDFT (RDFT form)

X[0] is the constant term. X[1] is the term at half the sample rate. For k = 1 to N/2 - 1, X[2k]
is the cosine part and X[2k + 1] the sine part. For n = 0 to N - 1:

out[n] = X[0] / 2 + (-1)^n x X[1] / 2 + sum over k = 1..N/2-1 of ( X[2k] x cos(2 pi k n / N) +
X[2k + 1] x sin(2 pi k n / N) )

The sign of the sine part is **plus**. There is no extra factor. Checked against the installed
library, N = 512: largest difference 1.5e-6 at a peak of 14.

## Overlap

For each coded channel, when this is not the first block (of the stream, or after a seek), mix the
first V outputs with the last V outputs of the previous block:

out[i] = ( prev[i] x (T - j) + out[i] x j ) / T

- RDFT: T = V and j = i. The interleaved samples are treated as one list.
- DCT: T = V x c and j = i x c + ch. Here c is the number of channels in this block (1 or 2) and
  ch is 0 or 1. So the right channel has a slightly different weight.

Then keep the last V outputs (N - V to N - 1) as `prev`. The first block is not mixed.

## Output of a block

- The block gives outputs 0 to N - V - 1. The last V are not output; they are only used in the
  next mix.
- DCT: N - N/16 samples per channel, each channel in its own list (planar). That is 480, 960 or
  1920.
- RDFT: N - N/16 values in total. They are already interleaved (left, right, left, ...). Per
  channel this is again 480, 960 or 1920.
- Scale: 32-bit floats, 1.0 = full scale (32768 in 16-bit). There is no clipping.

## More than 2 channels (DCT only)

Channels are coded in pairs, one block per pair: 0 and 1, then 2 and 3, and so on. A last odd
channel has a block with c = 1. Each pair's block has its own 2 skipped bits and its own 32-bit
alignment. One output frame needs all pairs. FFmpeg clears the first-block mark after the first
**pair**. So in the first frame, channels from number 2 (from 0) on are mixed with zeros, and fade
in over V samples.

## Errors

- A packet ends normally when exactly no bits are left after the alignment.
- Any error drops the rest of the packet. The bad block gives no output, and does not change the
  overlap state. Blocks already decoded stay valid.
- After the coefficient start tests there is no more end test. Missing bits are read as zero.

## Group lengths

The 4-bit code gives n = 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 32, or 64, for the
codes 0 to 15.
