---
type: Subsystem
title: SWF fonts and text in OpenSky
description: How OpenSky cuts glyphs, draws glyph paths, reads text tags, resolves fontconfig
  aliases, and draws HTML text.
tags: [format, swf, ui, font, text, scaleform]
---

# SWF fonts and text

The font and text tags are on [the Skyrim page](../../skyrim/formats/swf-text.md). The glyph atlas
is on [screen-space UI layer](screen-space-layer.md).

## DefineFont2 (48) and DefineFont3 (75)

OpenSky cuts each glyph out by offset, so padding between glyphs does not matter.

## Companion tags

OpenSky draws glyphs with its own CoreGraphics path, so it reads these tags but does not use
the FlashType hinting they carry. This is permanent: CoreGraphics covers each pixel by the
outline's exact area, and the zones only move stems to the pixel grid of a small text. It keeps
the per-glyph zone table raw.

## Glyph paths

A glyph's straight and quadratic edges become a CoreGraphics path. The path is scaled by
`fontSize / unitsPerEM` and flipped, because SWF glyph space points down and CoreGraphics
points up. The baseline is at the origin. Glyphs fill even-odd. A glyph with no edges (a
space) draws nothing.

A text's size in pixels is the scale of its height at right angles to the baseline. A glyph
below 92 pixels is an upright picture of the atlas, and its quad then turns, slants, and
stretches. A higher glyph under such a transform gets a picture of its transformed path, so it
is sharp. Three cases keep the upright picture: a line the field's bottom edge cuts, a made
bold, and an atlas that is more than half full.

A made bold widens the picture's coverage sideways. A made italic slants the path. Each form of
a font has its own atlas key.

## DefineEditText (37)

OpenSky decodes STRINGs leniently ([string decoding](../decisions/string-decoding.md)).

OpenSky reads `Indent` as SI16 (-2 twips).

OpenSky aligns before the flag word and reads it as two whole bytes, so the UI16 fields after
it are aligned. All vanilla text tags decode under this rule.

## fontconfig.txt

The style words of a `map` line pick the form of the font: `Futura Condensed` has a plain and a
bold one under the same name. OpenSky knows `Normal`, `Bold`, and `Italic`.

Other lines, such as `mapdefault`, are kept and reported as not understood.

To resolve an alias, OpenSky finds its `map` line, then looks for a font with that name in
the font libraries: exact match first, then without regard to case. It is not known whether
GFx matches a `map` name against a font's export name (see ExportAssets on
[SWF display list](swf-display-list.md)) or its internal name, so both are tried.

## HTML text

Each style draws as its own run, in its own font, size, and colour. Kerning applies only
inside one style, and only where `kerning` turned it on.

`<img>`: `hspace` and `align` have no effect
([AS2 display runtime](as2-display-runtime.md#text)).

`<b>` and `<i>` ask for that form of the style's font.
