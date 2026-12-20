---
type: Subsystem
title: Books
description: How OpenSky draws the book menu, the 3D book, and the page targets.
tags: [engine, menu, inventory]
---

# Books

The game's rules are on [the Skyrim page](../../skyrim/ui/books.md).

## The button bar

The bar under the pages is drawn as the [overlay movie](swf-layer.md#overlay-movie).

## In OpenSky

The book menu reads the model path from the `INAM` static when the item store loads. Opening a
book starts loading the model off the main thread; until it is in, nothing shows but the button
bar. Once it is in:

- The page shapes `Base Page1` to `Base Page4` draw page targets 0 to 3 as their colour textures.
  The paper under the text is the texture the model gave `Base Page1`.
- The menu movie no longer draws to the screen. Each frame draws all four pages: for each page
  `i` the menu calls `ShowPageAtOffset(i)` on `/BookMenu_mc`, and the renderer draws the movie
  stage into target `i`. Each page keeps its own slice of the movie's vertex ring, so the four
  draws of one frame do not overwrite each other. The stage, 300 by 475 pixels, keeps its shape
  inside the `PageText` rectangle.
- The movie is the book or the note that the model says, as the placement is. Until the model
  has loaded the movie waits; a model that fails, or a book without one, takes the record's
  `DATA` type.
- When the book has quest text data, its tokens are filled in before the rest of the engine's
  pass. OpenSky keeps the quest text data as a quest display name on the reference. A placed
  book takes its own; a book from the inventory takes the data of a reference with the same
  base, because OpenSky does not move the data onto the inventory entry.
- The text gets the engine's pass before `SetBookText`. The `img://` pictures load off the main
  thread first, and the movie starts once each has loaded or failed. Each picture goes into the
  movie as a bitmap exported under its `img://` name, which the `<img>` tag draws.
- The book scene uses its own coordinates, as described above. The renderer draws the book
  after the first-person arms, in the front 0.005 of the depth range, so the world never cuts
  into it. Its draws use the interface camera, no sun, no ambient light, no shadow, and no fog,
  and only the two book lights. The world's draws never take those lights. It casts no shadow.
- The graph steps on the wall clock, because the world clock stops while a menu is open.
- A turn sends `PageForward` or `PageBack` when the movie's left page changed, which is
  exactly when `TurnPage` returns true; the return value does not come back through
  `GameDelegate`. While
  `bPageFlipping` is true, every key waits, Accept and Cancel too. Cancel also waits for the
  opening glide.
- On close the menu calls `PrepForClose`, sends `Close`, and glides the book back to its start
  while every key waits. The menu closes when the glide ends. The pages keep what they showed.

`openskycli game debug book <id>` opens a book, and `game state menu` shows `bookModel`: the
`model`, the `phase` (`loading`, `opening`, `open`, `closing`, or `failed`), `note`, `flipping`,
`lastPageDrawn`, `posedBones` (the skinned bones the graph moved; 0 leaves the bind pose), and
`graphState` (the graph's active state, such as `BookOpened`).
