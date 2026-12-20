---
type: Subsystem
title: SWF display list in OpenSky
description: How OpenSky applies place rules, merges imported and loaded movies, runs buttons, and
  draws filters and clip layers.
tags: [format, swf, ui, scaleform]
---

# SWF display list

The tags and the vanilla census are on [the Skyrim page](../../skyrim/formats/swf-display-list.md).
The [AS2 runtime](as2-runtime.md) steps the frames after the first.

## Filters

The [SWF render layer](swf-layer.md#filters-and-blend-modes) draws them.

## Place rules

If the depth is empty, OpenSky skips the tag. When `Move` is set with a character ID, OpenSky
keeps the old values of absent fields, as Flash and GFx do.

## Clip layers and sprites

The renderer uses a counting stencil, because clip ranges can overlap. OpenSky stops at 16
levels of sprite nesting.

## ExportAssets (56)

When one character is exported under several names, OpenSky keeps the name that sorts first,
so the result is always the same.

## ImportAssets (57) and ImportAssets2 (71)

OpenSky resolves the import name through `fontconfig.txt` ([SWF text](swf-text.md)).

## Imported sprites

Without the imports the menu has 11 display nodes and no item list.

OpenSky merges the source movies into the importing movie. For each import URL:

1. Resolve the URL against the importing movie's folder, with `/` changed to `\` and all
   lowercase. `interface\inventorymenu.swf` plus `Inventory components/ItemCard.swf` gives
   `interface\inventory components\itemcard.swf`.
2. Shift every character ID in the source by `offset = (highest ID in use) + 1`. No two IDs
   can collide, and no lookup table is needed.
3. Merge the shifted characters, export names, import names, and DoInitAction blocks. Init
   actions go first, deepest import first, so an imported CLIK class is registered before
   anything creates it.
4. Point the placeholder ID at the character the source exports under the imported name.
   The placeholder also takes that linkage name, so the class constructor is found.

Every place that holds a character ID must shift: shapes, bitmap fills and line fills,
bitmaps, fonts, text records, edit texts, sprites, placements and removals in every frame,
and DoInitAction sprite IDs. One missed place gives a wrong movie with no error.

Limits: each source merges once, loops are stopped, and the depth limit is 4. A source whose
shifted IDs would not fit in UInt16 is not merged at all. An import whose characters are
never placed or exported again is skipped without reading the source. This keeps
`gfxfontlib.swf` out.

On `inventorymenu.swf`: 3 movies, 675 characters, 3 placeholders bound, 0 unresolved, 8
imports skipped. The 11 display nodes become 373. See
[inventory menu](inventory-menu.md).

## Loaded movies

The URL is a string in the actions, so OpenSky finds it before the movie runs. Every
pushed string or constant-pool string that ends in `.swf` is a candidate. OpenSky
resolves each one like an import URL and merges the source the same way, at an offset.
The merge also reserves one more ID. The source's root timeline becomes a sprite with
that ID.

When `loadClip` runs:

1. The target clip is replaced by a new clip of the loaded sprite. The new clip keeps
   the depth, name, matrix, colour transform, and visibility of the old one.
2. The source's DoInitAction blocks run once, the first time that movie loads.
3. The new clip starts. On the next tick the listener gets `onLoadStart`,
   `onLoadComplete`, and `onLoadInit`, as for an engine image.

A URL whose movie is not in the install is not merged. Its `loadClip` call still
fails, and the runtime reports the name as missing.

## Buttons

The runtime places a button as a stopped clip with three frames, `_up`, `_over`, and
`_down`. Each frame shows the records of that state. A pointer event moves the button to
the state it leads to, and the transitions run as clip events: `IdleToOverUp` as
`rollOver`, `OverDownToOverUp` as `release`, and so on. A button's actions run on its
parent timeline, as in Flash.
