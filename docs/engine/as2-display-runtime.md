---
type: Subsystem
title: AS2 display runtime
description: The clip tree ActionScript drives - the host seam, display objects, bring-up and
  timeline jumps, the property surface and its units, text, scene generation, the built-in
  classes, and what is left out on purpose.
tags: [engine, swf, actionscript, ui, scaleform]
---

# AS2 display runtime

The display runtime is the mutable clip tree behind the [AS2 runtime](as2-runtime.md). It
steps timelines and produces the draw commands the [SWF render layer](../rendering/swf-layer.md) draws.

## The host seam

Everything the interpreter cannot answer from its own objects leaves through one host protocol:
timeline commands (`ActionStop`, `ActionPlay`, `ActionGotoFrame`, `ActionGoToLabel`), numbered
display properties, target paths, path lookups, `_root`, `_parent`, `_level0`, and member reads and
writes. `ActionGetProperty` and `ActionSetProperty` take an index, but the spec does not give the
table, so the index-to-name mapping is as observed from the ActionScript property list.

Declining is normal: every method may answer nothing, and the interpreter counts a decline instead of
failing. Member lookups only ask the host for objects that carry a host payload, so ordinary misses
never reach it. The real host answers from the display tree. Its link back to the movie runtime is
weak, because the runtime owns the interpreter and the interpreter owns the host. A recording host
declines everything and logs each request, which measures a movie's demands without a display list.

## Display objects

A display object is one placed character: depth, instance name, matrix, color transform, clip depth,
visibility, and, for a clip, its timeline, playhead, and play state. Children are kept by depth and
read in rising depth, which is paint order.

A node keeps its SWF depth. ActionScript sees that depth minus 16384, as Flash does: content placed
by the timeline sits below 0, and `attachMovie`, `createEmptyMovieClip`, `duplicateMovieClip`, and
`swapDepths` with a number place a clip at 0 or above. So a script depth never replaces a timeline
child. CLIK's `TextArea` needs this: its `configUI` makes `container` at depth 1, while its
`textField` is placed at SWF depth 1. Source: the Adobe ActionScript 2.0 Language Reference,
`MovieClip.getDepth()` and `MovieClip.getNextHighestDepth()`. Depths are stored as 16 bits, so a
script depth above 49151 is clamped to the top slot.

Every node has an ActionScript object face. The node owns the object, and the object's host payload
points back at the node weakly. A strong pair would never be freed. The weak side also gives the
right behavior: a script that kept a removed clip sees its members turn `undefined` instead of
bringing it back.

A named instance is also a property of its parent's object. So a bare `panel` resolves from a frame
action, and `_root.panel._x` resolves through the ordinary member path. The host's child lookup is
the fallback.

Bounds are computed when asked: a leaf's character bounds, and a clip's union of its children's
transformed bounds. `_width` and `_height` are the axis-aligned size of the transformed box, so a
rotated clip is wider than its artwork, as in Flash.

## Bring-up

Bring-up runs in the order the vanilla menus need, because they are class libraries:

1. every `DoInitAction` block, in tag order, against the root clip;
2. the root's frame 1 control tags, which create characters as they are placed;
3. the root's frame 1 `DoAction` blocks.

Placing a sprite is where a movie comes alive. If the character has a linkage name
(`ExportAssets`) and a class was registered against it (`Object.registerClass`), the constructor runs
with the clip as `this`, and the class prototype becomes the clip's `__proto__`. A frame's
constructors run after all of the frame's placements, children before parents. So a constructor sees
its own children and also the siblings the same frame places after it. The order is inferred from
the race menu: its panel constructor reads the category list from a sibling clip placed later, and
the game shows that list, so the sibling must exist when the constructor runs. A clip a script
makes, with `attachMovie` or `duplicateMovieClip`, is constructed before the call returns,
because the script uses it next.
Every constructor of a frame runs before any `load` event of that frame. The race menu needs this
too: the panels' `onLoad` adds a `click` listener to the Done button, a sibling clip whose
constructor gives it `addEventListener`. In the other order the listener is lost, and Done and
the category arrows ignore a click.
A registered class may not extend `MovieClip`, so the built-in clip methods are also reachable
through the host after the prototype chain misses. Flash resolves those natively too.

Bring-up runs once. A host hook can run before it, for engine functions a movie calls from its own
`DoInitAction` blocks.

## Advancing and jumping

One tick moves every playing clip one frame, then sends `enterFrame` and fires timers that are due.
Stepping one frame forward applies only that frame's control tags.

Any other jump rebuilds the target state from frame 1, because a display list is the sum of every
step before it and tags carry no undo. The live children are then matched against it, not replaced.
A child the target frame still places at the same depth with the same character is kept. So a clip
can attach a handler to a child, jump its own timeline, and still find the handler. `tweenmenu.swf`
does exactly that: it puts `onRollOver` and `onMouseDown` on its four input rectangles in
`InitExtensions`, then opens with a `gotoAndPlay` two frames on. Rebuilding from scratch left the
menu unclickable. Children the target frame does not place are unloaded, except clips a script
made at depth 0 or above: Flash keeps those. New depths are created.

A kept child takes the target frame's matrix and colour, unless a script set them. Once a script
sets `_x`, `_y`, `_xscale`, `_yscale`, `_rotation`, `_width`, or `_height`, the timeline no longer
moves that child. Once it sets `_alpha`, the timeline no longer changes its colour. Flash does the
same. For example, the `startmenu.swf` constructor moves three PlayStation notices to
`_x = -10000`, off the stage. `sendMenuProperties` then starts a state that jumps the menu's
timeline, and the notices must stay where the script put them.

The target frame's `DoAction` blocks run. Skipped frames' blocks do not, matching `gotoAndStop`. A
frame action that jumps its own clip comes back into this path, so this nests at most 8 deep, and
dropped blocks are counted.

`gotoAndStop` and `gotoAndPlay` take a one-based frame number or a label. `ActionGotoFrame`'s operand
is zero-based, as the spec says. An unknown label is counted and leaves the playhead alone.

## Properties

ActionScript uses pixels and degrees. The display list uses twips and matrix terms. One constant
does every conversion (20 twips per pixel), because a wrong factor moves a whole menu without any
error.

| Property | Read | Write |
| --- | --- | --- |
| `_x`, `_y` | Translation / 20 | Rounded and clamped to the `Int32` twip range |
| `_xscale`, `_yscale` | Length of the matrix basis vector x 100 | Rescales that vector |
| `_width`, `_height` | Transformed bounding box / 20 | Rescales so the box matches |
| `_rotation` | `atan2(RotateSkew0, ScaleX)` in degrees | Rebuilds the linear part, keeping both lengths |
| `_alpha` | Color transform alpha multiplier x 100 | Sets that multiplier |
| `_visible` | Node flag | Node flag. A hidden node's subtree leaves the scene |
| `_name`, `_target` | Instance name, slash path | `_name` renames and rebinds the parent's property |
| `_currentframe`, `_totalframes`, `_framesloaded` | One-based playhead, frame count | Refused |
| `_xmouse`, `_ymouse` | The injected pointer in the node's own space, in pixels | Refused |
| `_droptarget`, `_url`, `_highquality`, `_focusrect`, `_soundbuftime`, `_quality` | Fixed answers | Refused |

The last row answers instead of declining, so a runtime with no window or sound does not fill the
missing-API tally with names that will never be implemented. CLIK's `__width` and `__height` are
ordinary properties, not display properties. The host declines them, so the write reaches the
object's own table.

## Text

A field's runtime text is, in order: an explicit assignment (`field.text = "..."` or `SetText`), the
value of its `VariableName` binding, then the character's `InitialText`. Writing the field writes the
bound variable back, so a movie that reads `_root.someVar` later sees the same string. The text
reaches the renderer as an override on the scene item, and the layout code lays out that run again
([SWF render layer](../rendering/swf-layer.md)).

A multiline field that wraps shows only the lines that fit its bounds, from `scroll` on. `maxscroll`,
`bottomScroll`, and the GFx `numLines` come from the same layout, so CLIK's `TextArea` and `ScrollBar`
scroll it. A field
with the `AutoSize` flag, or with GFx `textAutoSize` set by script, sizes its text to fit instead, so
it draws every line. A field with GFx `verticalAutoSize` set to `top`, `center`, or `bottom` grows
to hold its lines, so it draws every line too. Its height becomes the lines' height plus a
2-pixel gutter at the top and bottom. `top` keeps the top edge in place, `bottom` the bottom edge,
and `center` the middle, and `_height` reports the new size. The journal's quest description is
one. The dialogue topic rows are another: a row that wraps to two lines pushes the next row down.
When the bottom edge cuts the next line, that line is drawn too, clipped at the edge.
It does not count for `bottomScroll` or `maxscroll`.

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

Each carriage return (CR) and each line feed (LF) in `htmlText` ends a line and counts as one
character. GFx never joins them, so a CR LF pair gives two breaks with an empty line between
them. A line break inside `<p align>` starts a line with that alignment.

Line spacing, in twips (1/20 pixel):

- A glyph's ascent, descent, and leading are the font's values times the font size over a
  1024-unit EM square. A font whose ascent and descent are both 0 uses 960 and 64.
- A line's height is `round(max ascent + max descent)` over all its glyphs and pictures.
- The leading is the paragraph's, when one is set: `TextFormat.leading`, `<textformat
  leading='n'>`, or the field's `Leading`, in whole pixels. Without one, the line takes the
  largest font leading of its glyphs. The two are never added.
- The next line starts `round(height + leading)` below this line's top.
- The text sits 2 pixels in from each edge. Auto-size adds 4 pixels to the size.

Behaviour described from `SkyrimSE.exe` (SHA-256 `846efccf…402f`), through a clean-room read.
Whether the game divides DefineFont3 values by 20 at load is not confirmed; only the 1024 scale
at layout is.

OpenSky reads the leading only from the field's `Leading` in its `DefineEditText` layout.
`TextFormat.leading` and `<textformat leading='n'>` are not read, so such text takes the font
leading.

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

`createTextField` makes a field with the given name, depth, position, and size, and the runtime
keeps its definition under a character id counted down from 65535. As in the game, the field asks
for `Times New Roman` at 12 points in black, which draws only when a font library maps that name
([finding a font](../formats/swf-text.md#finding-a-font-in-the-game)). The one vanilla use, the
journal's `LevelText`, is hidden.

`setTextFormat(format)` and `setNewTextFormat(format)` set the `font`, `size`, and `color` a
`TextFormat` gives, and keep what it leaves out. A field draws in one format, so both apply to the
whole field, and the forms with a character range are ignored. `getTextFormat` and
`getNewTextFormat` answer the field's font name, size in points, and colour as `0xRRGGBB`. The
font name is looked up like a field's own: through the font map, then the movie's fonts by name.

## Scene generation

The runtime produces the same scene command stream as the static scene builder, with the same clip
semantics and paint order. So the renderer reads one stream type and never learns whether
ActionScript is running. An idle movie produces no new scene, so it costs nothing.

At most 4,096 nodes are created, so a runaway `attachMovie` loop is counted instead of using up
memory. Every tree walk stops at depth 32.

## Built-in classes

These are Flash and Scaleform GFx built-ins with no spec behind them, rebuilt from public ActionScript
2 documentation and observed bytecode.

- `MovieClip.prototype`: `play`, `stop`, `gotoAndPlay`, `gotoAndStop`, `nextFrame`, `prevFrame`,
  `getDepth`, `getNextHighestDepth`, `getInstanceAtDepth`, `swapDepths`, `removeMovieClip`,
  `attachMovie`, `createEmptyMovieClip`, `hitTest`, `toString`, `getBounds`, `localToGlobal`,
  `globalToLocal`, and `duplicateMovieClip`.
- `TextField.prototype`: `SetText` and `SetTextHTML` (GFx additions, 595 calls across 31 vanilla
  movies), and `setTextFormat`, `getTextFormat`, `setNewTextFormat`, and `getNewTextFormat`, which are
  accepted and ignored, because layout draws one font and color per field. `addListener` and
  `removeListener` keep a list on each field; a change of `scroll` sends `onScroller` to it, which
  CLIK's `ScrollBar` uses. `selectable` answers the inverse of the DefineEditText `NoSelect` flag until
  a script sets it.
- `Stage`: a plain object. `width` and `height` come from the movie's `FrameSize`: OpenSky letterboxes
  instead of reflowing, so the stage never resizes. `visibleRect` covers the full frame. `safeRect`
  is the frame minus 15 stage pixels on every side. The vanilla `MovieClip.Lock` helper places a
  clip at `visibleRect.x + safeRect.x` from the left edge, and the same on the other edges, so the
  `x` and `y` of `safeRect` act as an inset. Measured in the Windows game under Wine (2026-11-01,
  1280x720 window): in its race menu the category bar's top line, the bottom bar's line, and the
  Done key each sit 15 stage pixels further in than in OpenSky without an inset. The game's ini
  files hold no safe-zone key, so 15 is the game's built-in default.
- `Selection`: `setFocus` and `getFocus` round-trip a focus target. Range queries answer -1.
- `Object`, `Function` (`call`, `apply`), `Array`, `String`, `Number`, `Boolean`, `Math`,
  `ASSetPropFlags`, `isNaN`, `parseInt`, `parseFloat`, `NaN`, `Infinity`, the global `random(n)`,
  `flash.geom.Point`, and `flash.geom.Rectangle`. These follow ECMA-262 3rd edition section 15, as
  ActionScript does. `Point` and `Rectangle` print their numbers as AS2 does, such as
  `(x=1, y=2.5)`.
- `Key`, `Mouse`, and the timer functions ([AS2 input](as2-input.md)), and `ExternalInterface`
  and `fscommand` ([GameDelegate bridge](as2-game-delegate.md)).

`Math.random` draws from a seeded xorshift64\* generator owned by the runtime, so a menu that animates
on random values still draws the same frame twice.

`MovieClipLoader` loads engine images and the interface movies the loading movie names ([loaded
movies](../formats/swf-display-list.md#loaded-movies)). An image slot is a named blank bitmap that the
engine adds to the movie before it starts, with a rectangle shape filled by it.
`loadClip("img://name", target)` places that shape in the target at depth 0, then sends
`onLoadStart`, `onLoadComplete`, and `onLoadInit` on the next tick. The engine paints the slot's
texture later, so the picture can change without a reload. A movie URL replaces the target with the
loaded movie's root and reports the same events. Any other URL, or a slot that does not exist,
reports `onLoadError` on the next tick. Flash reports later too, and a component that calls
`loadClip` from its constructor must not be re-entered. CLIK's icon loader then gives up cleanly.

## Left out on purpose

- A Swift copy of the CLIK and `gfx` library. None is needed: `EventDispatcher`, `FocusHandler`,
  `NavigationCode`, `InputDelegate`, and the controls ship inside the movies as bytecode the
  interpreter runs.
- Text input. No key event edits a field.
- Opcodes no vanilla movie uses: `ActionWith`, `ActionTry`, `ActionThrow`, `ActionSetTarget`,
  `ActionSetTarget2`, `ActionGetURL`, `ActionGetURL2`, `ActionWaitForFrame`, `ActionWaitForFrame2`,
  and `ActionEnumerate` (only `ActionEnumerate2` occurs). They parse and run as counted no-ops.
- `Key.isToggled` answers false. OpenSky injects keys and owns no keyboard, so a toggle state would
  be invented.
