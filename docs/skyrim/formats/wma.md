---
type: File Format
title: Windows Media Audio 2 stream
description: The bitstream of Windows Media Audio 2, the codec inside xWMA files - packets,
  frames, blocks, exponents, coefficients, and the inverse transform.
tags: [format, audio, wma, xwma, codec]
---

# Windows Media Audio 2 (tag 0x0161)

Skyrim's music and voice files are [xWMA](xwm.md) files that hold this codec.

## References

- FFmpeg 9.0.2 (LGPL): the `libavcodec` decoder files `wma.c`, `wmadec.c`, `wmadata.h`, and
  `wma_freqs.c`.
- FFmpeg 8.0 (LGPL): the exponent delta code table and the xWMA container reader.

"The reference" on this page is that decoder.

Notation: $F$ is the frame length, $N$ the length of the current block, and $s = \log_2(F/N)$ the
"size index", 0 for a full frame. $R$ is the sample rate and $C$ the channel count. Bits are read
most significant bit first.

## 0. Flags: read this first

The decoder needs 16 bits of flags. They are the little-endian 16-bit word at byte 4 of the
extradata, used only when the extradata has 6 bytes or more. With less, the flags are 0.

| Bit | Meaning |
|---|---|
| 0 (value 1) | exponents use delta Huffman codes; clear = line spectral form |
| 1 (value 2) | bit reservoir, and a packet header |
| 2 (value 4) | variable block lengths |
| 3-4 | a count used for the number of block sizes |

**xWMA files (RIFF type "XWMA", as in Skyrim) have no extradata. The container reader then supplies
flags = 31 (0x1F).** So all three features are ON and the count field is 3. The flags
must be 31: a value of 0 gives noise.

Special case: if the extradata has 8 bytes or more, the word at byte 4 is exactly 0x000D, and
variable blocks are on, then variable blocks are switched off. (This depends on the extradata size,
not on the block align.) It does not apply to xWMA.

The block align (packet size in bytes) must not be zero.

## 1. Values from the header

Refuse when $R > 50000$, $C > 2$, or the bit rate is not above 0. The bit rate $r$ is the average
bytes per second of the format header times 8.

**Frame length.** $R \le 16000$: 512. $R \le 22050$: 1024. Otherwise: 2048.

**Number of block sizes.** Without variable blocks: 1. With them, the count is one
more than flags bits 3-4. If $\lfloor r / C \rfloor \ge 32000$, add 2. Limit the count to
$\log_2 F - 7$. The number of sizes is the count plus 1. Sizes are $F$, $F/2$, $F/4$ and so on, down
to 128 at the smallest. With flags 31, all of them are present (5 sizes for 2048, 4 for 1024, 3 for
512).

**Bits per sample.** $b = r / (C R)$, in single precision. $b' = 1.6\,b$ for stereo, and $b' = b$
for mono.

**Byte offset bit count.** $\lfloor \log_2 \lfloor b F / 8 + 0.5 \rfloor \rfloor + 2$. The log of 0
counts as 0. If the result is more than 22, refuse the file.

**Normalised rate** $R_1$: the largest of 44100, 22050, 16000, 11025, 8000 that is not above $R$.
Below 8000 it is $R$ itself.

**Noise coding and high limit.** Start with noise coding on, and $H = R/2$.

| $R_1$ | Rule |
|---|---|
| 44100 | $b' \ge 0.61$: noise off. Else $0.4 H$ |
| 22050 | $b' \ge 1.16$: noise off. Else $b' \ge 0.72$: $0.7 H$. Else $0.6 H$ |
| 16000 | $b > 0.5$: $0.5 H$. Else $0.3 H$ |
| 11025 | $0.7 H$ |
| 8000 | $b \le 0.625$: $0.5 H$. Else $b > 0.75$: noise off. Else $0.65 H$ |
| other | $b \ge 0.8$: $0.75 H$. Else $b \ge 0.6$: $0.6 H$. Else $0.5 H$ |

**Coefficient table pair.** Pair 2 by default. If $R \ge 32000$ (the real rate): $b' < 0.72$ gives
pair 0, else $b' < 1.16$ gives pair 1. Pair $p$ is tables $2p$ and $2p + 1$. The first is normal.
The second is for channel 1 in a block with mid/side stereo.

**Coefficient range.** Start is 0. End for size index $s$ is
$\lfloor (F - \lfloor 9F / 100 \rfloor) / 2^s \rfloor$. For $F = 2048$: 1864, 932, 466, 233, 116.

## 2. Exponent bands

For size index $s$, let $a = \log_2 F - 7 - s$. So $a = 0$ is a block of 128, 1 is 256, 2 is 512.

- If $a < 3$ and $R \ge 22050$, use the tabled widths. Choose by real rate: $R \ge 44100$ uses
  "44100"; else $R \ge 32000$ uses "32000"; else "22050". In each, the list at position $a$ is the
  row of band widths.
- Otherwise compute. Set the last place $l = 0$. For each critical frequency $f$ in order, the next
  place is $q = 4 \lfloor (2 N f - 2 R) / (4 R) \rfloor$, in integers and at most $N$. If $q > l$,
  add a band of width $q - l$. If $q \ge N$, stop. Set $l = q$.

**High bands** (noise coding only). High start is $\lfloor 2 N H / R + 0.5 \rfloor$. Walk the
exponent bands. Clip each to the range from high start to coefficient end. Each band with width
above 0 after clipping is one high band. They touch each other and fill the range exactly.

## 3. Packets

Each packet is exactly "block align" bytes. Bytes after that are ignored. A shorter packet is an
error and gives no samples.

### Without reservoir

One packet is one frame, starting at bit 0. Variable block state carries on between packets (see 4).

### With reservoir

Header:

1. 4 bits: packet index. Ignore.
2. 4 bits: frame count $K$.
3. (byte offset bit count + 3) bits: the bit offset $E$. This is the number of bits, straight after
   the header, that finish the frame started in the previous packet(s).

The decoder keeps a **saved tail**: bytes, plus a count 0-7 of bits to skip at its start. At the
start of the stream it is empty.

Frames produced by the packet: $M = K$ when the tail is not empty, $M = K - 1$ when it is empty. So
$K$ includes the frame that ends here. When the tail is missing that frame cannot be decoded and is
not output at all. **The packet gives $M F$ samples per channel.**

Steps when $M > 0$:

1. Read $E$. If $E$ is more than the bits left in the packet: error.
2. If the tail is not empty: append the next $E$ bits to the tail bytes. The tail always ends on a
   byte boundary, as it held whole bytes to the end of its packet. Skip the saved 0-7 bits, then
   decode one frame from there. Any bits left over are dropped. This is output frame 1 and takes one
   from $M$. Do NOT reset the block lengths before this frame.
3. If the tail is empty: skip the $E$ bits.
4. Go to bit position $8 + (o + 3) + E$ in the packet, with $o$ the byte offset bit count. Set the
   "block lengths reset" flag.
5. Decode the remaining $M$ frames one after the other. There is no alignment between frames.
6. The current bit position $P$ starts the new tail. Save the packet bytes from byte
   $\lfloor P / 8 \rfloor$ to the end, with skip count $P \bmod 8$. If $P$ is past the end of the
   packet: error.

If the new tail has 0 bytes, it counts as empty for the next packet.

**$M = 0$** ($K = 1$ and no tail, or $K = 0$ with a tail): if 8 bits or fewer remain, it is an
error. Otherwise the packet gives no samples, and every byte after the first byte is appended to the
tail. The skip count does not change. FFmpeg counts the tail wrongly after this, but normal files do
not reach it.

**$M < 0$** ($K = 0$ and no tail): error, no samples.

**Size limit:** the tail may not go above 32768 bytes: error.

### After an error

An error gives no samples for the whole packet, even if earlier frames in it were good. An error
inside a frame, a bad $E$, or a tail that is too long or negative makes the tail empty. The next
packet then drops its first partial frame and goes on. The errors "$M < 0$", "$M = 0$ with no bits",
"packet too short" and "frame start past the packet end" return without touching the tail. The
overlap buffer, exponents, noise position and block lengths are not cleared. Blocks already added to
the overlap buffer stay there.

### Start, end, flush

- **The first $2F$ samples of the output are dropped** (4096 for $F = 2048$). Decode them as normal,
  then drop them. Checked sample by sample on one Skyrim file, and by length on a second: the FFmpeg
  program's output equals the full decode minus exactly $2F$ samples at the start. The overlap
  buffer starts as zeros. Before this drop, the first $F$ output samples are a fade-in from that
  empty overlap.
- At the end of the stream, one extra frame of $F$ samples is given once. It is the first $F$ values
  of the overlap buffer, as they are (already windowed). An unfinished tail is dropped.
- On a flush (a seek), the tail and its skip count are cleared, and the next $2F$ output samples
  are dropped. The overlap buffer, exponents and noise position are kept.
- Total for a clean file: $F \sum M + F - 2F = F (\sum M - 1)$. With no errors,
  $\sum M = \sum K - 1$. Checked: 4655104 samples for a file with 288 packets, and 1134592 for one
  with 93.

## 4. Frame and block layout

A frame is a run of blocks whose lengths add to exactly $F$. It has no header. Each block has, in
order:

**a. Block lengths** (only with variable blocks). The width is $\lfloor \log_2(n - 1) \rfloor + 1$
bits for $n$ sizes: 3 bits for 5 or more sizes, 2 bits for 3 or 4, 1 bit for 2.

- If the reset flag is set: clear it, then read three fields: previous size index, current size
  index, next size index.
- Otherwise: previous = current, current = next, then read one field: next size index.
- A value not below the number of sizes is an error.

The state passes from frame to frame and from packet to packet. Only the flag from packet step 4
resets it. If a packet has no frame after the joined one, the flag stays set. The next packet's
joined frame then starts with three fields. Without variable blocks: all three are $F$ and no bits
are read.

If the block position plus $N$ is above $F$: error.

**b.** Stereo only: 1 bit, mid/side.

**c.** 1 bit per channel: channel is coded.

If no channel is coded, the block ends here. Go to the inverse transform (section 7) with silence.

**d. Total gain.** $G = 1$. Read 7 bits and add them to $G$. Repeat while the 7-bit value was 127.
If fewer than 7 bits are left: error. One gain serves both channels.

Escape level width from $G$: below 15: 13 bits. Below 32: 12. Below 40: 11. Below 45: 10. Else 9.

Coefficient count per channel starts as the coefficient end for this size (section 1).

**e. High bands** (only with noise coding). Two passes:

1. For each coded channel, for each high band: 1 bit. If set, the band is noise filled, and its
   width is taken from that channel's coefficient count.
2. For each coded channel, for each flagged band: the gain in dB. The first flagged band of the
   channel is 7 bits minus 19. Each later one is the previous value plus a delta (high band gain
   code: symbol index - 18).

**f. Exponents.** If $N = F$ they are always present, with no flag. For a shorter block read 1 bit:
1 = present, 0 = reuse. When present, read the exponents of each coded channel in order (section 5),
and store the size index $e$ they belong to, per channel. When reused, each channel keeps its old
curve, old maximum and old $e$. Error if a coded channel has never had exponents. A channel not
coded in the block keeps its old ones.

**g. Coefficients** of each coded channel in order, run-level coded. Version 2 has no alignment
between channels.

### Run-level codes

Table: second of the pair for channel 1 when mid/side is on, otherwise the first.

Symbols: 0 = escape, 1 = end of block, 2 and up = (run, level). Build these from the run counts of
the table: entry 0 is the number of symbols with level 1, entry 1 with level 2, and so on. Within
one level the run counts 0, 1, 2 ... Symbols go in that order from symbol 2.

Set all $N$ values to zero. Start at position 0. While position < coefficient count:

- End of block: stop.
- Normal: add run to the position. Read 1 sign bit: **1 = positive, 0 = negative**. Store the level.
  Add 1 to the position.
- Escape: read the level (escape level width bits, unsigned), then the run ($\log_2 F$ bits: the
  frame, not the block). Add the run. Read the sign bit, as above. Store, add 1.

When the position reaches the count, the channel ends **without** an end code. If the final position
is more than the count, it is an error for the frame. (The reference writes with the index wrapped
modulo $N$ before it finds this.) A level of 0 from an escape is legal.

## 5. Exponents

### Delta Huffman form (flag bit 0 set; Skyrim)

Value $x$ starts at 36 for each channel and each new set. For each exponent band of this block size:
read a scale code and add the symbol minus 60 to $x$. Valid $x$ is -60 to 95; outside is an error.
The curve is $10^{x/16}$ for every coefficient in the band. The bands cover the whole block, and
none is skipped. Maximum = the largest curve value in the set. The first band is also a delta
from 36. (Single precision values of a table with 14 digits.)

### Line spectral form (flag bit 0 clear)

10 indices. Widths in order: 3, 4, 4, 4, 4, 4, 4, 4, 3, 3 bits. Index $j$ picks the value $c_j$ from
row $j$ of the line spectral codebook.

For $i = 0$ to $N - 1$:

```math
\begin{aligned}
w &= 2 \cos(\pi i / F) \\
q &= \tfrac{1}{2} \prod_{j \in \{0, 2, 4, 6, 8\}} (w - c_j) \\
p &= \tfrac{1}{2} \prod_{j \in \{1, 3, 5, 7, 9\}} (w - c_j) \\
\text{curve}_i &= \left( p^2 (2 - w) + q^2 (2 + w) \right)^{-1/4}
\end{aligned}
```

The cosine uses $F$, not $N$: short blocks use only the first part of its range.

The maximum is the largest of the $N$ curve values. The reference uses a piecewise linear
approximation for the power: 128 equal segments of the mantissa, exact at the segment ends. It is
always a little high, by at most about $2.4 \times 10^{-6}$ relative (plus single precision
rounding). The exact power is good enough.

## 6. Dequantisation

Noise coding must be exact in order, because all channels share one noise position.

**Multiplier** per channel, with $c_{\max}$ the maximum: $m = 10^{G/20} / c_{\max} / (N/2)$. The
maximum is the stored maximum of the curve in use, also when it is reused.

**Curve lookup across sizes.** Coefficient $i$ of a block with size index $s$, and a curve from size
index $e$: read curve entry $\lfloor i\, 2^s / 2^e \rfloor$.

### Noise coding off

Value $i$ is the coefficient times its curve entry times $m$, for $i$ below the coefficient end. It
is zero from there to $N$.

### Noise generator

8192 single precision values, made once. Seed is an unsigned 32-bit number, start 1. For each entry
the seed becomes $314159 \cdot \text{seed} + 1$, wrapped at 32 bits. The entry is the seed, read as
a signed number, times $2^{-31} \sqrt{3}\, Z$. $Z$ is 0.02 with Huffman exponents and 0.04 with the
line spectral form. The first entry uses the seed after one step (314160). The position starts at 0
when the decoder opens. It goes up by 1 for each value used, modulo 8192. It never resets, across
channels, blocks, frames and errors. Blocks or channels that are not coded use none.

### Noise coding on

For each coded channel in order, fill values from 0 to $N - 1$. Regions in order: main (0 to high
start), then each high band, then above the coefficient end. (The low noise region is empty in
version 2.) Each value takes one noise entry $z$, in order.

The curve position works per region: each region has a base $B$. The value at $i$ inside the region
uses curve entry $B + \lfloor i\, 2^s / 2^e \rfloor$. After a region of width $n$, $B$ goes up by
$\lfloor n\, 2^s / 2^e \rfloor$. $B$ is 0 for the main region. For the high band **power** sums
below, $B$ starts at $\lfloor h\, 2^s / 2^e \rfloor$, with $h$ the high start. This equals the plain
lookup unless $e > s$ and a width does not divide evenly. Use the region form to match exactly.

First, for each flagged high band, get the power: the mean of the squared curve over its $n$
coefficients. $P_b$ is the power of band $b$, and $P_l$ that of the **last flagged** band.

- **Main region and high bands not flagged:** value = (coefficient + $z$) · curve · $m$.
  Coefficients come in order from the decoded list. Flagged bands take none, so the list is compact:
  after a flagged band the next unflagged band goes on where the list stopped.
- **Flagged high band:** value = $z$ · curve · $k$. With $g$ the band gain in dB:
  $k = \sqrt{P_b / P_l} \cdot 10^{g/20} / (c_{\max} Z) / (N/2)$. The total gain $G$ is not in this
  formula.
- **Above the coefficient end:** value = $z$ · $m$ · one fixed curve entry for all. The entry is $B$
  after the last region, plus $\lfloor -2^s / 2^e \rfloor$. When $s \ge e$ this is $2^{s-e}$ entries
  back. When $s < e$ it is 1 entry back.

### Mid/side

Only when the mid/side bit is set and channel 1 is coded. If channel 0 is not coded, use zeros for
it and treat it as coded. Then for each value: left = ch0 + ch1, right = ch0 - ch1. No scale factor.
It is done before the inverse transform.

If mid/side is set and **only channel 0** is coded: both channels get the transform of channel 0
(not halved). If mid/side is set and no channel is coded: both are silent. Without mid/side, a
channel that is not coded gives silence. It still goes through the window step.

## 7. Inverse transform and output

Input $X_k$ for $k = 0$ to $N - 1$. Output $y_n$ for $n = 0$ to $2N - 1$:

```math
y_n = -\frac{1}{32768} \sum_{k=0}^{N-1} X_k
\cos\left( \frac{\pi}{N} \left(n + \tfrac{1}{2} + \tfrac{N}{2}\right) \left(k + \tfrac{1}{2}\right) \right)
```

Note the **minus sign**. There is no other factor (no $2/N$; the division by $N/2$ is already in
$m$). This was checked with a numeric test against the real transform library: the formula with the
minus sign agrees to $10^{-6}$.

**Window.** For length $L$ and $i = 0$ to $L - 1$, the rising half is
$W_L[i] = \sin\left( (i + \tfrac{1}{2}) \pi / (2L) \right)$.

**Overlap buffer**, per channel: $2F$ values. The block's $2N$ outputs go at start position
$A = F/2 + p - N/2$. The block position $p$ is the sum of the lengths of the earlier blocks in this
frame.

Left half ($n = 0$ to $N - 1$), with the previous size $N_p$:

- $N \le N_p$: add $y_n W_N[n]$ to the buffer at $A + n$.
- $N > N_p$: $g = (N - N_p)/2$. The first $g$ values leave the buffer as it is. The next $N_p$
  values add $y$ times $W_{N_p}$, its index counted from 0. The last $g$ values **overwrite** the
  buffer with $y$.

Right half ($n = 0$ to $N - 1$, at $A + N + n$, source $y_{N+n}$), with the next size $N_x$. Always
**overwrite**:

- $N \le N_x$: $y\, W_N[N - 1 - n]$.
- $N > N_x$: $g = (N - N_x)/2$. The first $g$ are $y$. The next $N_x$ are $y$ times $W_{N_x}$
  reversed. The last $g$ are 0.

The same steps run for blocks with no coded channel, with $y = 0$.

**End of a frame:** output the first $F$ values of the buffer. Then move the second $F$ values to
the front. The second half does not need clearing, as the right halves overwrite it.

## 8. Errors

- A coefficient position beyond the count, an exponent out of -60 to 95, a size index out of range,
  blocks longer than the frame, and missing exponents are errors. See "After an error".
- Reads past the end give zero bits. Only the total gain step checks for them, and packet step 6
  finds an overrun inside the packet. A joined frame that reads too far is not reported.

## 9. Tables

The exponent delta code has 121 symbols, and the delta is symbol - 60. The high band gain code has
37 symbols, and the delta is symbol - 18. Each of the 6 coefficient codes has the two special
symbols and one symbol for each run and level pair.

The line spectral codebook has 10 rows. Rows 0, 8, and 9 have 8 values, and the others have 16.

### Where the tables come from

- The critical frequencies are the Bark scale of human hearing. The last one, 24500 Hz, is not on
  the scale; [MultimediaWiki](https://wiki.multimedia.cx/index.php/Windows_Media_Audio) lists it.
- The windows, the noise, and the curve come from the formulas above.
- The prefix codes, their run counts, and the band widths for short blocks are the values in FFmpeg.
  No other source with a clear origin was found.
