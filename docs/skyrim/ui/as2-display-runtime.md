---
type: Game Behaviour
title: AS2 display runtime
description: "How the game lays out and measures text in a menu movie: html text, line spacing, the text methods a movie calls, and the stage safe area."
tags: [engine, swf, actionscript, ui, scaleform]
---

# AS2 display runtime

The game's menu movies run on Scaleform GFx. These are the text layout rules and the stage values it
gives them.

## Text

`htmlText` takes its styles from the tags ([HTML text](../formats/swf-text.md#html-text)).
`<img src='name' width='w' height='h' vspace='v'>` draws the bitmap the movie exports under
`name` in the line, `w` by `h` pixels. A size the tag leaves out, or gives as 0, comes from the
bitmap. Width and height scale on their own, so a tag with only `width` stretches the picture.
The tag also takes `id`, `hspace`, and `align` (`baseline`, `left`, `right`), but `hspace` and
`align` change nothing.

The picture is always inline, like one large glyph at the pen. It does not float, and text does
not wrap beside it. It advances the pen by its width plus 2 pixels. Let `scaleY` be the shown
height over the bitmap's height. The picture's bottom sits `scaleY × (1 - vspace)` pixels below
the baseline, so with `vspace` 0 it hangs 1 scaled pixel below it, and a positive `vspace`
raises it. The part above the baseline counts as its ascent and the part below as its descent,
so a tall picture makes a tall line.

Reading `htmlText` back gives the HTML as it was assigned,
or the field's authored HTML, so a script that adds to it keeps its styles and pictures.

Each carriage return (CR) and each line feed (LF) ends a line and counts as one character. GFx
never joins them, so a CR LF pair gives two breaks with an empty line between them. It is the same
in `text`, in `htmlText`, and in a string the game sets. A line break inside `<p align>` starts a
line with that alignment. With `condenseWhite` on, each run of white space in `htmlText`, line ends
too, becomes one space. Some menus [change the CR first](messages.md#line-ends).

Line spacing, in twips (1/20 pixel):

- A glyph's ascent, descent, and leading are the font's values times the font size over a
  1024-unit EM square. A font whose ascent and descent are both 0 uses 960 and 64.
- A line's height is `round(max ascent + max descent)` over all its glyphs and pictures.
- The leading is the paragraph's, when one is set: `TextFormat.leading`, `<textformat
  leading='n'>`, or the field's `Leading`, in whole pixels. Without one, the line takes the
  largest font leading of its glyphs. The two are never added.
- The next line starts `round(height + leading)` below this line's top.
- The text sits 2 pixels in from each edge. Auto-size adds 4 pixels to the size.

### Text colour and text format

A field keeps two formats: one for the text that is there, and a default for later text. Both start
as the field's definition.

| A script does | The text that is there | The default for later text |
| --- | --- | --- |
| `setTextFormat(format)` | Changes | Stays |
| `setNewTextFormat(format)` | Stays | Changes |
| `textColor = 0xRRGGBB` | Takes the colour, with alpha 255 | Takes the colour, keeps its alpha |
| `text = …` | Takes the default | Stays |
| `htmlText = …` | Takes the definition, then the tags | Goes back to the definition |

Example: a field with alpha 204 gets `textColor = X` and then a new `text`. The text shows colour X
with alpha 204.

`getTextFormat` gives the format of the text. On an empty field nothing in it is set, and a format
with nothing set changes nothing. Reading `textColor` gives only `0xRRGGBB`.

The alpha of a format:

- A format from `getTextFormat` carries the alpha of the text. Writing its `color` changes only red,
  green, and blue. So reading the format, writing `text`, and setting the format again keeps the
  alpha. The vanilla movies do this in their shared `SetText`.
- A format made with `new TextFormat()` has alpha 255 once its `color` is set. So has a format whose
  `color` was cleared and set again.
- Without a `color`, neither colour nor alpha of the text change, unless `alpha` is set.
- `alpha` is a percent from 0 to 100, and exists only when the movie has set `_global.gfxExtensions`.
  A value outside is clamped and a fraction is cut off. The stored alpha is the percent × 255 / 100,
  cut down. Reading gives alpha × 100 / 255. It is missing when the format has no `color`.

### Measuring

The text layout scales DefineFont3 values by 1024.
Three GFx text methods read the field's layout, in pixels from the field's top-left corner:

- `getLineOffset(line)` gives the index of the line's first character, or -1 for a negative line
  or one past the last line.
- `getCharBoundaries(index)` gives a `flash.geom.Rectangle` around the character. `x` is its left
  edge plus 2 pixels, `y` its line's top plus 2 pixels, counted from line 0 whatever `scroll`
  is. The width is its advance and the height the line height without leading. It gives `null`
  for a line break, so also for the first index of an empty line, and for an index at or past
  the end. With no argument it gives `undefined`.
- `getLineMetrics(line)` gives `x`, `width`, `height`, `ascent`, `descent`, and `leading`.

The journal uses the first two to start its objective list below the last line of a quest
description, and the third to place each bottom bar button after its label. `numLines` counts
every laid-out line of any field. A `Rectangle` reads `left`, `top`, `right`, and `bottom`.

Two more methods and a property let a movie cut text:

- `getLineIndexAtPoint(x, y)` gives the line under `y`, counting the lines above `scroll`, or -1
  above line 0 or below the last line. `x` plays no part, and no gutter is taken off. A line
  spans its height and its leading, and a `y` on the edge between two lines gives the lower one.
  With fewer than 2 arguments it gives `undefined`.
- `replaceText(begin, end, text)` puts `text` in place of the characters from `begin` up to
  `end`. A negative `begin` or `end`, or `begin` past `end`, changes nothing. An `end` past the
  text stops at its end. A `begin` past the end adds `text` at the end, so an empty `text`
  changes nothing. Styles, paragraph alignments, and `<img>` pictures after the cut move with
  their text.
- `length` gives the number of characters, in UTF-16 units. Each line break counts as 1.

The book movie cuts each page out of the whole text this way. Example: for a page from line 10
to line 20, it removes the text before the first character of line 10, then the text from the
first character of line 20 on ([books](books.md#the-pages)).

## Stage

The vanilla `MovieClip.Lock` helper places a clip at `visibleRect.x + safeRect.x` from the left
edge, and the same on the other edges, so the `x` and `y` of `safeRect` act as an inset. `safeRect`
is the frame minus 15 stage pixels on every side. 15 is the game's built-in default; its ini files
hold no safe-zone key.
