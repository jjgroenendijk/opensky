---
type: File Format
title: Bink 1 picture stream
description: The picture packets of a Bink 1 movie - the value bundles, block types,
  coefficients, and integer transform.
tags: [format, video, audio, bink, codec]
---

# Bink 1 picture stream

The container is on the [Bink movie](bink.md) page. The sound packets are on the
[Bink sound](bink-audio.md) page.

## References

- FFmpeg 9.0.2 (LGPL): the `libavcodec` files `bink.c`, `binkdata.h`, and `binkdsp.c`.

All integer maths is signed 32-bit with wrap unless stated. "Floor shift" means arithmetic right
shift. $W$ and $H$ are the picture size.

## Words used

- The raster index is $\text{column} + 8 \cdot \text{row}$, in an 8x8 block. Row 0 is the top.
- Scan position = index into `scanOrder`, which gives a raster index. Nothing is transposed.
- "Read n bits" = an unsigned number of n bits. Bits come least significant first inside each byte,
  bytes in file order. The first bit read is bit 0 of the result.

## 1. Video packet

- The packet is one continuous bit stream, least significant bit first. This equals little-endian
  32-bit words read from bit 0.
- The packet here is only the video part, after the container's audio parts.
- Reads past the end give zero bits. FFmpeg tests the remaining bits only in the places named below.

Order in the packet, revision i:

1. If the alpha flag is set (container video flags, bit value 0x00100000): skip 32 bits, then decode
   the alpha plane. It has full luma size.
2. Skip 32 bits. The content is not used.
3. Luma plane (Y).
4. First chroma plane. This is **V**.
5. Second chroma plane. This is **U**.

After each plane (alpha too) skip to the next multiple of 32 bits, counted from the packet start.
After each of the three colour planes, if the position is at or past the end of the packet, stop:
the other planes are not decoded, and this is not an error.

The greyscale flag (0x00020000) is **ignored** by the decoder. The picture format stays YUV 4:2:0.
If a greyscale packet ends after Y, the early stop above applies and chroma keeps what was in the
new buffer.

There is no plane header field in revision i, apart from the trees in section 2.

### Sizes

| Item | Luma and alpha | Chroma |
|---|---|---|
| Blocks across, $b_w$ | $\lfloor (W + 7) / 8 \rfloor$ | $\lfloor (W + 15) / 16 \rfloor$ |
| Blocks down, $b_h$ | $\lfloor (H + 7) / 8 \rfloor$ | $\lfloor (H + 15) / 16 \rfloor$ |
| Plane width for length fields, $p_w$ | $W$ | $\lfloor W / 2 \rfloor$ |

Take the larger of $p_w$ and 8, rounded up to a multiple of 8. Call the result $a_w$. For some
chroma widths ($W = 16n + 1$) $a_w / 8$ is smaller than $b_w$; use each one exactly where section 2
says.

A 16x16 block can start at the last column or row when $b_w$ or $b_h$ is odd. It then writes 8
pixels outside the block grid. Allocate planes with at least an even number of blocks each way.

### Reference picture

- The reference is the previous successfully decoded picture, same plane. Every picture is a
  reference. There is no reordering. New pixels go to a new picture, never on top of the reference.
- If a picture fails, no picture is output, and the reference stays the older one.
- On the first picture there is no reference. The decoder uses the new picture itself as reference.
  FFmpeg's new buffers are normally zero-filled, so skip blocks give 0 in Y, U and V. Valid files do
  not depend on it. Treating the missing reference as all zero is the safe choice.
- The key-picture mark has no effect on decoding.

### How the other revisions differ

- **f, g**: no 32-bit skips (before alpha or before Y); chroma order is U then V; colour values use
  the sign rule in section 2. f and g are treated the same.
- **h**: no 32-bit skips; chroma order V then U, as in i; colour values use the sign rule.
- **k**: as i, plus: (a) each plane starts with one bit; if 1, read 8 bits and fill the whole plane
  ($W \times H$, or half of each, rounded down, for chroma) with that value, then align to 32 bits,
  and the plane is finished; (b) block-type counts are changed, see section 2; (c) the picture is
  marked full range.

## 2. Value bundles

Each plane has nine lists of values ("bundles"). Values are read from the stream in batches, and the
blocks take them one by one, in order.

The count field of a bundle has $\lfloor \log_2(n + 511) \rfloor + 1$ bits, with $n$ from this
table:

| No. | Bundle | $n$ |
|---|---|---|
| 1 | Block types | $a_w / 8$ |
| 2 | Sub-block types (for 16x16) | $\lfloor a_w / 16 \rfloor$ |
| 3 | Colours | $64\, b_w$ |
| 4 | Patterns | $8\, b_w$ |
| 5 | Motion X | as bundle 1 |
| 6 | Motion Y | as bundle 1 |
| 7 | Intra DC | as bundle 1 |
| 8 | Inter DC | as bundle 1 |
| 9 | Runs | $48\, b_w$ |

### Start of a plane

For bundles 1 to 9, in order:

- Bundle 3 first reads 16 trees for the high nibble (numbers 0 to 15), then its own tree for the low
  nibble. The "last high nibble" state becomes 0.
- Bundles 7 and 8 read nothing.
- All others read one tree.
- Every bundle becomes empty and "open".

### Trees

There are 16 static prefix codes, `treeCodes`, each with 16 leaves. `lengths[n]` is the code length
of leaf n. `codes[n]` holds the code with its **first sent bit in bit 0**. No length is
above 7. A tree in the stream picks one static code and gives a symbol (0 to 15) to each leaf:

1. Error if fewer than 4 bits remain. Read 4 bits: the static code number.
2. If it is 0: leaf n has symbol n. Nothing more is read.
3. Otherwise read 1 bit.
4. If that bit is 1 (list form): read 3 bits, `L`. Read `L` + 1 symbols of 4 bits; they go to leaves
   0 to `L`. The remaining leaves get all symbols not yet named, in rising order, until 16 leaves
   are full.
5. If that bit is 0 (merge form): read 2 bits, `M`. Start with the list 0 to 15. Do `M` + 1 passes.
   In pass $p$ (from 0), the list is made of sorted pieces of size $2^p$. Merge each neighbouring
   pair of pieces, from left to right, into one piece of double size:
   - Read 1 bit. 0 takes the next item of the left piece, 1 takes the next item of the right piece.
   - Repeat while both pieces have items. When one is empty, copy the rest of the other. This reads
     no bits.
   - The final list gives the symbols of leaves 0 to 15.

To read a symbol: decode one leaf with the static code, then map it.

### When a refill happens

At the start of **every block row** (every 8 pixel lines), before any block of the row, try to
refill bundles 1 to 9 in order. For each bundle:

1. If the bundle is closed, do nothing.
2. If it still has unused values, do nothing. No bits are read.
3. Otherwise read the count `t` with the width above. If `t` is 0, the bundle closes for the rest of
   the plane.
4. Read `t` values as below.

Blocks can use values from a batch for several rows. Batches are never mixed inside a row.

**Block types and sub-block types.** (Revision k only: after the zero test, `t` becomes `t` XOR 187;
if that is 0, the bundle closes.) Read 1 bit (error if none left).

- 1: read 4 bits. All `t` values are this number.
- 0: decode symbols until `t` values exist. A symbol 0 to 11 is a value, and becomes the "last
  type". A symbol 12, 13, 14, 15 repeats the last type 4, 8, 12 or 32 times. "Last type" is 0 at the
  start of each refill and is not changed by a repeat. Error if a repeat goes past `t`.

**Colours.** Read 1 bit (error if none left).

- 1: read one colour. All `t` values are this colour.
- 0: read `t` colours (error if fewer than 2 bits remain before a colour).
- One colour: decode the high nibble with the high-nibble tree whose number is the last high nibble.
  It becomes the new last high nibble. Then decode the low nibble with the bundle's own tree. The
  value is $16 \cdot \text{high} + \text{low}$.
- The last high nibble is kept between refills in one plane.
- Revision i and k: the value is used as it is, 0 to 255. Revisions f, g, h: bit 7 is a sign and
  bits 0 to 6 are a size. The result is $128 + \text{size}$, or $128 - \text{size}$ when bit 7 is
  set.

**Patterns.** No form bit. Each of `t` values is two symbols from the same tree: first the low
nibble, then the high nibble. Error if fewer than 2 bits remain before a value.

**Motion X and motion Y.** Read 1 bit (error if none left).

- 1: read 4 bits. If not 0, read 1 sign bit (1 = negative). All `t` values are this number.
- 0: each of `t` values is a symbol. If it is not 0, one sign bit follows it directly (1 =
  negative).
- Range is -15 to 15.

**Intra DC and inter DC.** `t` counts the first value too.

- First value, intra: 11 bits, unsigned. First value, inter: 10 bits, then 1 sign bit if the size is
  not
  0. Error if fewer than 11 (intra) or 10 (inter) bits remain before it.
- The remaining `t` - 1 values come in groups of 8; the last group may be shorter. For each group
  read 4 bits, `n`.
- If `n` is 0, all values of the group equal the previous value.
- Otherwise each value reads `n` bits, and a sign bit if they are not 0. This is a difference to the
  value before it. Error if a value leaves -32768 to 32767.

**Runs.** Read 1 bit (error if none left). 1: read 4 bits, all `t` values are this number. 0: `t`
symbols. Range is 0 to 15.

Taking a value from a bundle with none left is not checked in FFmpeg (it reads old memory). Valid
files do not do it; treat it as an error.

## 3. Blocks

Go through block rows from top to bottom, and each row from left to right. For each position take
one block type.

| Type | Meaning |
|---|---|
| 0 | Skip |
| 1 | Scaled 16x16 |
| 2 | Motion |
| 3 | Run |
| 4 | Motion + residue |
| 5 | Intra DCT |
| 6 | Fill |
| 7 | Motion + inter DCT |
| 8 | Two-colour pattern |
| 9 | Raw |
| other | Error |

**Scaled and rows.** Rows and columns count from 0. If the type is 1 and the row **or** the column
is odd, nothing is drawn: move on by two block positions, and take no other value. So the lower half
of each 16x16 block costs one type value 1 in the odd row. If row and column are both even, draw the
16x16 block here, then move on by two positions. The second position does not take a type.

**Skip (0).** Copy the 8x8 block at the same place from the reference.

**Scaled (1).** Take one sub-block type. Allowed: 3, 5, 6, 8, 9. Any other is an error.

- 6 (fill): take one colour and fill 16x16.
- Others: decode an 8x8 block exactly as the normal type below, but into a temporary block. Then
  draw each pixel as 2x2 equal pixels.
- All bits and bundle values are the same as for the normal 8x8 type. In a run block here, it is an
  error if fewer than 4 bits remain at the start.

**Motion (2).** Take one X value, then one Y value. Copy the 8x8 block from the reference moved by
$(X, Y)$, whole pixels only. Positive $X$ is right, positive $Y$ is down.

- The block must stay inside the reference: $0 \le x \le 8 (b_w - 1)$ and $0 \le y \le 8 (b_h - 1)$.
  Outside is an error that ends the picture.

**Run (3).** Read 4 bits: the row of `runPatterns`. It gives the raster index for each step. Start
with filled = 0. Repeat:

1. Take one value from the runs bundle; the run is the value plus 1. Add it to filled. Error if
   filled > 64.
2. Read 1 bit from the stream.
3. If 1: take one colour and put it in the next `run` pattern places. If 0: take `run` colours, one
   for each place.
4. Repeat while filled < 63.

If filled is exactly 63 at the end, take one colour for the last place. No run value and no bit are
read for it.

**Motion + residue (4).** Do the motion copy first. Then read 7 bits, the change limit, and read the
residue (section 4). Add the 64 residue numbers to the pixels, raster order, **keeping only the low
8 bits** (wrap, no clipping).

**Intra (5).** Coefficient 0 is the next intra DC value. Read the coefficients (section 4),
dequantise with `intraQuantisers`, do the inverse transform, and put the result in the block.

**Fill (6).** Take one colour; fill 8x8.

**Motion + inter DCT (7).** Do the motion copy. Coefficient 0 is the next inter DC value. Read the
coefficients, dequantise with `interQuantisers`, do the inverse transform, and add the result to the
pixels with 8-bit wrap.

**Pattern (8).** Take two colours, A then B. Then for each of the 8 lines take one pattern value.
Its bit 0 is the left pixel, bit 7 the right pixel. 0 gives A, 1 gives B.

**Raw (9).** Take 64 colours in raster order.

## 4. Coefficients and residue

Both use a work list. Each entry has a position `c` (a scan position) and a kind 0 to 3. An entry
with position 0 and kind 0 is **dead**: it is passed without reading a bit.

### DCT coefficients

All coefficients except number 0 start at 0. Error if fewer than 4 bits remain.

Start list, in order: (4, kind 0), (24, kind 0), (44, kind 0), (1, kind 3), (2, kind 3), (3, kind
3).

Read 4 bits, $P$. For bit level $b = P - 1$ down to 0 (no pass when $P = 0$), walk the list from the
front of the list, as it is at the start of this pass, to its current end:

- Dead entry: go to the next entry.
- Read 1 bit. If 0: go to the next entry.
- If 1, act by kind:
  - **Kind 0**: change this entry to (c + 4, kind 1). Then do "four children" for the old c. **Stay
    on this entry**: it is tested again at once, with a new bit, as kind 1.
  - **Kind 1**: change this entry to (c, kind 2). Append three entries at the end of the list, in
    order: (c + 4, kind 2), (c + 8, kind 2), (c + 12, kind 2). **Stay on this entry**: it is tested
    again at once with a new bit, as kind 2.
  - **Kind 2**: make this entry dead. Do "four children" for c. Then go to the next entry.
  - **Kind 3**: read a coefficient for c. Make this entry dead. Go to the next entry.

"Four children" for c: for each of c, c + 1, c + 2, c + 3, in order, read 1 bit.

- 1: insert (child, kind 3) at the **front** of the list. It is not visited in this pass, because
  the walk is already past the front. Each insert goes before the earlier ones, so the next pass
  sees the newest first.
- 0: read a coefficient for this child now.

Entries appended at the end **are** visited in the same pass.

"Read a coefficient" at bit level $b$: read $b$ bits, add $2^b$, then read 1 sign bit (1 =
negative). At $b = 0$ this is only the sign bit, and the value is 1 or -1. Store it at raster index
`scanOrder[c]`. A coefficient is set once; it is not refined later.

After all passes, read 4 bits: the quantiser row, 0 to 15. They are always read, also when $P = 0$.

### Dequantise

The quantiser tables are indexed `[row][scan position]`, **not** by raster index.

- Coefficient 0: value x `table[row][0]`, then floor shift right by 11. This is always done.
- Each coefficient that was read, with scan position c: value x `table[row][c]`, low 32 bits taken
  as signed, then floor shift right by 11.

There is no rounding term. Negative numbers round down.

### Residue

All 64 numbers start at 0. The change limit $L$ is the 7-bit number read before.

Start list: (4, kind 0), (24, kind 0), (44, kind 0), (0, kind 2). The last entry is not dead.

Read 3 bits, $m$. For a mask of $2^m$, halving down to 1:

1. For each number that is already set, in the order in which they were set, read 1 bit. If it is 1,
   move the number away from zero by mask (add if it is positive, subtract if negative), then lower
   $L$ by 1. If $L$ is now below 0, the residue ends at once.
2. Walk the list with the same rules as above for kinds 0, 1, 2, 3, and for children. Here "read a
   coefficient" means: read 1 sign bit, set the number at raster index `scanOrder[c]` to mask or
   -mask, and remember it as set. Then lower $L$ by 1. If $L$ is now below 0, the residue ends at
   once.

So up to $L + 1$ changes are done; the last one still counts. When it ends, no more bits are read
for the block. There is no quantiser and no transform.

## 5. Inverse transform

Input: 64 integers in raster order. First transform the 8 **columns**, keeping full integers. Then
transform the 8 **rows** of that result.

One 1-D transform of $x_0$ to $x_7$. $M(k, v)$ means $\lfloor k v / 2048 \rfloor$, with the product
kept to its low 32 bits as a signed number.

```math
\begin{aligned}
a_0 &= x_0 + x_4 & a_1 &= x_0 - x_4 \\
a_2 &= x_2 + x_6 & a_3 &= M(2896, x_2 - x_6) \\
a_4 &= x_5 + x_3 & a_5 &= x_5 - x_3 \\
a_6 &= x_1 + x_7 & a_7 &= x_1 - x_7 \\
b_0 &= a_4 + a_6 & b_1 &= M(3784, a_5 + a_7) \\
b_2 &= M(-5352, a_5) - b_0 + b_1 & b_3 &= M(2896, a_6 - a_4) - b_2 \\
b_4 &= M(2217, a_7) + b_3 - b_1
\end{aligned}
```

Outputs:

| Output | Value |
|---|---|
| $y_0$ | $a_0 + a_2 + b_0$ |
| $y_1$ | $a_1 + a_3 - a_2 + b_2$ |
| $y_2$ | $a_1 - a_3 + a_2 + b_3$ |
| $y_3$ | $a_0 - a_2 - b_4$ |
| $y_4$ | $a_0 - a_2 + b_4$ |
| $y_5$ | $a_1 - a_3 + a_2 - b_3$ |
| $y_6$ | $a_1 + a_3 - a_2 - b_2$ |
| $y_7$ | $a_0 + a_2 - b_0$ |

- Column pass: outputs are used as they are. A column with $x_1$ to $x_7$ all 0 gives $x_0$ eight
  times (the formula gives the same).
- Row pass: each output is $\lfloor (y + 127) / 256 \rfloor$. Note 127, not 128.
- Put: store the **low 8 bits**. There is no clipping to 0..255.
- Add: pixel + result, keep the low 8 bits. No clipping.

## 6. Output

- Planar 8-bit YUV 4:2:0. With the alpha flag there is a fourth plane of full size. The alpha flag
  decides the format for the whole stream.
- Output plane order is Y, U, V, (A). In the stream it is (A), Y, V, U for revisions h, i, k.
- Visible size: $W \times H$ for Y and A; half of each, rounded **up**, for U and V. Cut the extra
  block pixels.
- The range mark is limited (16 to 235) for all revisions but k, which is full. The decoder does not
  change pixel values. It sets no colour matrix.

## 7. Where the tables come from

- The scan order goes through cells of 2x2 numbers, so 16 cell places give all 64.
- The bits of the prefix codes follow from their lengths: the codes count up. Codes 0 and 1 give the
  bits of one length to their leaves in numeric order instead.
- The code lengths, the run paths, and the quantiser tables are the values in FFmpeg 9.0.2. The
  quantisers come close to $4096 \cdot s_{row} \cdot s_{column} \cdot \text{level}$, but 84 of the
  2048 numbers differ by 1 from every such formula tried, so the exact numbers are needed.
