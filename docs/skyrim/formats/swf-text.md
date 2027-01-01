---
type: File Format
title: SWF fonts and text
description: DefineFont2/3, the font companion tags, DefineText and DefineEditText, the Scaleform
  fontconfig.txt mapping, HTML text, kerning, made bold and italic, and how a glyph is drawn.
tags: [format, swf, ui, font, text, scaleform]
---

# SWF fonts and text

This page covers the font and text tags in a SWF movie, and the Scaleform file that maps
font names. The container is on [SWF](swf.md).

Reference: Adobe SWF File Format Specification v19, chapter 10 "Fonts and Text"
(pp. 173-182).

## DefineFont2 (48) and DefineFont3 (75)

The body is `FontID` UI16, a flag byte (MSB first: `HasLayout`, `ShiftJIS`, `SmallText`,
`ANSI`, `WideOffsets`, `WideCodes`, `Italic`, `Bold`), `LanguageCode` UI8, a
length-prefixed `FontName`, `NumGlyphs` UI16, then:

- OffsetTable: `NumGlyphs` offsets plus one `CodeTableOffset`. Each is UI32 with
  `WideOffsets`, else UI16. Offsets count from the start of the OffsetTable.
- GlyphShapeTable: one bare SHAPE per glyph (`NumFillBits`, `NumLineBits`, shape records,
  no style arrays). Fill index 0 is off and 1 is on. See
  [SWF shapes](swf-shapes.md).
- CodeTable: `NumGlyphs` character codes, UI16 with `WideCodes`, else UI8.
- Layout, only with `HasLayout`: `FontAscent`, `FontDescent`, `FontLeading` SI16, an SI16
  advance per glyph, a bit-packed RECT per glyph, then `KerningCount` UI16 and the kerning
  records (a code pair sized by `WideCodes`, then an SI16 adjustment).

DefineFont3 has the same bytes, but its glyph and layout values use an EM square 20 times
finer (spec p. 179). The EM square is 1024 units for DefineFont2 and 20480 for DefineFont3.
To get pixels, multiply by `fontSize / unitsPerEM`. The game lays text out on a 1024-unit EM
for every font, which gives the same result. Whether it divides DefineFont3 values by 20 at load
is not confirmed.

A device-font placeholder has `NumGlyphs == 0` and no OffsetTable, CodeTable, or layout.
`hudmenu.swf` has one.

## Companion tags

The font companion tags carry FlashType hinting:

- DefineFontAlignZones (73): `FontID` UI16 and `CSMTableHint` UB[2]. The per-glyph zone
  table needs the font's glyph count.
- CSMTextSettings (74): `TextID`, `UseFlashType`, `GridFit`, and `Thickness` and
  `Sharpness` as FLOAT32.
- DefineFontName (88): the full font name and the copyright string.

## DefineText (11) and DefineText2 (33)

The body is `CharacterID` UI16, `TextBounds` RECT, `TextMatrix` MATRIX, `GlyphBits` UI8,
`AdvanceBits` UI8, then TEXTRECORDs up to a zero byte.

Each TEXTRECORD starts with a byte-aligned flag byte. It selects optional changes in this
order: font ID and text height, color, x offset, y offset. Then comes `GlyphCount` UI8 and
that many GLYPHENTRYs: `GlyphIndex` UB[GlyphBits] and `GlyphAdvance` SB[AdvanceBits]. The
next record aligns to a byte again. A record without a field keeps the value from earlier
records. DefineText2 colors are RGBA; DefineText colors are RGB. Glyph indices point into
the current font's glyph table, so no text shaping is needed.

## DefineEditText (37)

The body is `CharacterID` UI16, `Bounds` RECT, then a 16-bit flag word, MSB first:
`HasText`, `WordWrap`, `Multiline`, `Password`, `ReadOnly`, `HasTextColor`, `HasMaxLength`,
`HasFont`, `HasFontClass`, `AutoSize`, `HasLayout`, `NoSelect`, `Border`, `WasStatic`,
`HTML`, `UseOutlines`.

The flags turn on these fields, in order:

| field | present when |
| --- | --- |
| `FontID` UI16 | `HasFont` |
| `FontClass` STRING | `HasFontClass` |
| `FontHeight` UI16 | `HasFont` or `HasFontClass` |
| `TextColor` RGBA | `HasTextColor` |
| `MaxLength` UI16 | `HasMaxLength` |
| `Align` UI8, `LeftMargin` UI16, `RightMargin` UI16, `Indent` SI16, `Leading` SI16 | `HasLayout` |
| `VariableName` STRING | always |
| `InitialText` STRING | `HasText` |

STRINGs end with a zero byte. SWF 6 and later say strings are UTF-8, but older movies use
code-page bytes. An HTML field keeps its markup; see
[HTML text](#html-text).

The spec gives `Indent` as UI16, but `craftingmenu.swf` stores 65534 there for the bottom bar's
skill label. Read unsigned, the name lands about 3,000 pixels to the right; the game draws it in
place.

Byte alignment: the spec says only RECT and MATRIX align.

## Fitting text and field

A field can grow to its text, and a text can be scaled to its field. Sizes here are in pixels of
the field's own space. The game counts in twips, 1/20 of a pixel. Between the edge of the field and
its text there is always a gutter of 2 pixels. The inner box is the field without the gutters.

### The field grows

The `AutoSize` flag and the script properties `autoSize` and `verticalAutoSize` switch two things:
whether the width grows with the text, and whether the height does.

| Set | Width grows | Height grows |
| --- | --- | --- |
| `AutoSize` flag | yes, unless the field has both `WordWrap` and `Multiline` | yes |
| `autoSize` on | yes, unless the field wraps | yes |
| `autoSize` changed from on to `"none"` | no | no |
| `verticalAutoSize` other than `"none"` | as before | yes |
| `verticalAutoSize` `"none"` | as before | no |

- The new width is the widest line plus 4. The line counts its spaces at the end, its left margin,
  and its indent. The right margin counts only for right-aligned and centred lines.
- The new height is the height of the lines plus 4. The leading counts between the lines, not after
  the last one. An empty last line, after a line break at the end, counts only in a field the player
  types in.
- A centred or right-aligned line is placed by its width up to the last visible character. The
  spaces at its end, such as the one it wraps at, do not move it. A no-break space counts as
  visible.
- An empty text leaves a field of 4 by 4, or 4 high when its width does not grow. A field the player
  types in keeps one line.
- `autoSize` names the side that stays: `"left"`, `"right"`, or the middle with `"center"`. `true` is
  `"left"` and `false` is `"none"`. Another value switches it on and keeps the side it had. The
  `AutoSize` flag keeps the left side. The alignment of the text does not matter.
- `verticalAlign` and `verticalAutoSize` share one value for the edge that stays: `"top"` and
  `"none"` the top, `"bottom"` the bottom, `"center"` the middle.
- Switched off, the field keeps its grown size and place.

`autoSize` reads `"none"` until a script switches it on, also for a field with the `AutoSize` flag.
Writing `"none"` there first changes nothing. `verticalAutoSize` reads `"none"` while the height does
not grow. A change of `wordWrap` or `multiline` works both switches out again from `autoSize` alone.

Example: a field 100 wide at `_x` 0 has a text 36 wide. With `autoSize` `"center"` its `_width`
becomes 40 and its `_x` 30.

`_x` and `_y` are the top left corner of the box, so they move with it. After a new text format,
`verticalAlign`, or `textAutoSize` alone they still show the old corner.

A script can write `_width` or `_height` of such a field. The box is then sized again at once. Only
two cases keep a larger size until the text or its format changes: a larger width with the left side
and left-aligned lines, and a larger height with the top edge.

### The text is scaled

`textAutoSize` scales the text inside the finished box. `"shrink"` only makes it smaller, `"fit"`
also larger.

1. The text is laid out at its normal size.
2. The scale is the smaller of inner width to text width, and inner height to text height.
3. The finished lines are scaled. They do not wrap again, so a wrapped text that is too tall also
   becomes narrower.

The lowest line stays at least 6 pixels high (ascent plus descent). A text that still does not fit
scrolls. The font size is cut down to 1/16 of a pixel, and each advance to a whole twip. Right-aligned
and centred lines are placed again in the inner box. A box that has grown to its text gives the
scale 1.

### The place of a text in a taller field

`verticalAlign` places the text at the top, the middle, or the bottom. With `"none"` it stands at the
top. One case differs: with `textAutoSize` on, a field that is not multiline centres it. A text taller
than the field always starts at the top.

### What a script reads

- `textWidth` and `textHeight` are the text's size without the gutters, cut down to a whole pixel.
- `getLineMetrics(line)` gives the line's own `width`, without margins. Spaces at the end count for
  left-aligned and justified lines only. `height` is ascent plus descent, and `leading` is apart.
- `getCharBoundaries(index)` counts `x` from the start of the character's line plus the gutter.

## fontconfig.txt

The game has `Interface/fontconfig.txt`. It maps font names used by movies (aliases) to fonts
defined in font library movies. No public specification exists. This grammar is what the
vanilla file shows:

- `fontlib "<Interface\movie.swf>"` declares a movie whose fonts back the aliases. The path
  is relative to the install and already has the `Interface\` prefix.
- `map "$Alias" = "FontName" [Style ...]` maps an alias such as `$EverywhereFont` to a font.
  Style words (`Normal`, `Bold`, `Italic`) may follow.
- `#` starts a comment to the end of the line, outside quotes. Blank lines are ignored.

- `validNameChars <characters>` lists the characters a typed name may use: everything after the
  keyword to the end of the line, read as written, quotes and spaces included.

### Finding a font in the game

The game reads the file one command per line, without regard to case. A line that starts with `[`
is skipped. A style word after a `map` line forces that style on the text; with no style word, or
an unknown one, the text keeps its own style. `validNameChars` sets the characters a name may use.

The game looks for a font in this order:

1. The `map` lines turn the asked name into the font's real name.
2. The movie's own fonts and its imports. An import can lead on to a font library.
3. The font libraries.
4. The font libraries again, now also taking fonts that are not marked as device fonts.

The operating system's fonts are never used. A text field with no font named asks for
`Times New Roman`, size 12, black, by the same order, so it shows only through a `map` line or a
font library. When nothing matches, the game logs the missing font once per field. The text is
laid out but draws no glyphs. The game's own debug text uses `$ConsoleFont`.

## HTML text

An HTML field's `InitialText`, and a string a script assigns to `htmlText`, is a small set of
Flash HTML. The tags vanilla uses are `<p align>`, `<font face size color letterSpacing
kerning>`, `<b>`, and `<img>`.

- `<font>` starts a style that holds until its `</font>`. `color` is `#RRGGBB`. `size` is in
  pixels, so `size='20'` is 400 twips. `face` names a font, usually a fontconfig alias such as
  `$EverywhereBoldFont`. `letterSpacing` adds pixels after each character. A tag inside
  another keeps the outer values it does not set. `color` keeps the alpha of the text around the
  tag. `alpha='#80'` sets the alpha, in hex from `#00` to `#FF`. Without the `#` it is ignored.
- A text written to `htmlText` starts from the colour and alpha of the field's definition, not from
  a format a script set before.
- `<p align>` sets the paragraph's alignment: `left`, `right`, `center`, or `justify`.
  `</p>` and `<br>` end a line. The plain text gets a carriage return there, as Flash's `text`
  shows it, but not for the last `</p>`.
- `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&nbsp;`, and numeric entities such as `&#65;`
  decode to their characters. An unknown one stays as written.
- `<img>` draws a bitmap in the line ([its place](../ui/as2-display-runtime.md#text)). It uses
  `src`, `id`, `width`, `height`, and `vspace`, which moves the bitmap up or down. The game reads
  `hspace` and `align` but never uses them.
- Vanilla picks a bold font through `face`.

### Kerning

Kerning moves two neighbour letters closer together or further apart, by a value the font stores
for that pair.

- Each run of text has its own kerning setting. It is off by default, and a text field's own
  definition does not turn it on. So without an attribute no pairs are used.
- `kerning='1'`, or any whole number above 0, turns the pairs on. `kerning='0'` turns them off.
- A `<font>` without the attribute keeps the setting of the text around it. So does a negative
  number, or a value that is not a number.
- The pair value times the font scale is added between the two letters, together with the letter
  spacing. An image between two letters breaks the pair.

## Made bold and italic

For bold or italic text the game first looks for the font in that exact style. When that style is
missing, it takes the plain style and changes the shapes:

- Bold makes the outline wider, sideways only, by 0.055 × font size in total. That is 0.0275 × font
  size on each side.
- Italic slants the glyph by 0.28 radians, about 16 degrees. A point moves sideways by 0.2875 × its
  height.

Example: made bold at size 20 is 1.1 pixels wider, 0.55 on each side.

## Drawing a glyph

A glyph is drawn from a picture in the glyph cache or from its own shape. The size on screen
decides. This size is the text height on the render target, measured at right angles to the
baseline. A turn, a slant, or a sideways stretch does not change it.

| Size on screen | Drawn from |
| --- | --- |
| Below 92 pixels | An upright picture in the cache, drawn with the text's full matrix |
| 92 pixels or more | The glyph's shape, with the text's full matrix |

So small text that is turned, slanted, or stretched is a turned, slanted, or stretched picture. The
picture is as high as the glyph's own bounds at that size, rounded outward.

There are two exceptions. Text with a blur, a shadow, or a glow always uses pictures, made smaller
to fit. When the cache is full, a glyph is drawn from its shape. The cache is one texture of
2048 × 2048 with 8 bits a pixel.

The size of the picture depends on the text field's anti-aliasing setting:

- Text set for readability uses a picture at the exact size, rounded to a whole pixel. It snaps to
  whole pixels on the screen only when it is upright.
- Other text takes its size plus a quarter, and rounds up to the next of these sizes: 2, 4, 6, 8,
  12, 16, 18, 22, 26, 32, 36, 40, 45, 50, 56, 64, 72, 80, 90, 108, 128, 147, 168, 194, 222, 256. The
  picture is then scaled to the real size.

Example: other text 30 pixels high gives 37.5, so its picture is made at 40 and drawn smaller.

## Vanilla fonts and text

- 97 fonts. 96 have a layout block. 54,988 glyphs: 54,987 have a code, and 34,379 have
  edges (the rest are blank, such as spaces). 17,336 kerning pairs.
- 676 DefineEditText (655 with initial text, 582 HTML) and no DefineText or DefineText2.
  All vanilla UI text is dynamic. The HTML tags in the initial texts: 642 `<p>` (60 with
  `align`), 589 `<font>` (all with `face`, 586 also with `size`, `color`, `letterSpacing`, and
  `kerning`), and 84 `<b>`.
- `fontconfig.txt` declares 3 font libraries (`fonts_console.swf`, `fonts_en.swf`,
  `fonts_cclub.swf`) and 20 `map` aliases. All 20 resolve.
- All 595 edit texts with content find a font and lay out 14,643 glyphs, none missing.
  Without ImportAssets, 523 of them find no font. One font name has no match anywhere:
  `Times New Roman` in `hudmenu.swf`.
