---
type: Subsystem
title: Books
description: How a carried book or note opens in the book menu, and what reading it
  teaches.
tags: [engine, menu, inventory]
---

# Books

Using a book or a note in the inventory closes the inventory and opens the book menu on its
text. Activating a book that lies in the world opens it too, without picking it up. The text
is the `BOOK` record's `DESC`, from the `.dlstrings` table
([localized strings](../formats/strings.md)). A record with the note flag opens as a note.

## Reading

Reading takes effect when the book opens, as in the game:

- A skill book raises its skill once ([skill books](skill-advancement.md)).
- A spell tome teaches its spell ([spellcasting](spellcasting.md)).

## The movie

`Interface\book.swf` lays the text out on pages itself. `BookMenu.onLoad` registers three
callbacks:

| Call | What it does |
| --- | --- |
| `SetBookText(text, isNote)` | Loads the text as HTML. `isNote` is true when the model lacks a page node |
| `TurnPage(delta)` | Turns the pages: 2 or -2 for a book, 1 or -1 for a note. Returns whether it turned |
| `PrepForClose` | Lets the movie end its page animation |

Left and right arrows turn the pages, and Escape closes the book.

### The text the movie gets

The text is the record's localized `DESC`. When the item carries quest text data, the engine
first fills in its text tokens, such as `<Alias=Name>`. Without that data the text goes to the
movie unchanged, tokens included.

The quest text data names an owner quest and the quest's instance. It sits on the book's
reference, or on its inventory entry, so it travels with the item. A reference gets it when it
fills a reference alias that has a Display Name or the "Uses Stored Text" flag. Data that
already belongs to another quest is not overwritten. The tokens:

- `<Alias=Name>` gives the display name of the alias's reference. `<Alias=Player>` always works.
- `<Alias.Sub=Name>` takes an actor sub-tag: `Pronoun`, `PronounObj`, `PronounPos`,
  `PronounPosObj`, `PronounRef`, `PronounInt`, `Gender`, `ShortName`, or a race sub-tag. Any
  other sub-tag gives the full name. "Cap" in the sub-tag capitalises the first letter.
- `<Global=EditorID>` works only for a global in the quest's text globals. It shows the value
  with no decimals, or two decimals for a float global.
- `<Relationship.…=…>` tokens are filled in too, and `<BaseName>` inside an alias display name
  means the reference's base name.
- A token with no `=` stays as written.
- An empty alias, an unknown alias or global, or a quest that cannot be found gives
  `sInvalidTagString`, "[...]" (set by `Dawnguard.esm`).

The same filler serves message boxes, quest objectives, the journal, HUD notifications, dialogue
text, and reference display names. Behaviour described from `SkyrimSE.exe` (SHA-256
`846efccf…402f`), through a clean-room read.

Then the engine makes one pass over the text:

- Each carriage return (CR) becomes a space. A line feed (LF) stays. So the CR LF line ends of
  the vanilla text reach the movie as a space and an LF.
- Inside a tag, from `<` to `>`, each double quote becomes a single quote.
- For each tag that starts `<img src=` and a quote, the path after `img://` is lowercased, and
  each `/` becomes `\`. The engine then loads that picture for the movie: as a PNG when the
  name ends in PNG, otherwise as a texture.

It adds or removes no other tags and leaves `[pagebreak]` alone. Example: the vanilla books
start their text with an illuminated first letter, such as
`<img src='img://Textures/Interface/Books/Illuminated_Letters/L_letter.png'>ate in the Second Era`.
The movie gets `img://textures\interface\books\illuminated_letters\l_letter.png`. All 385 such
tags in the vanilla strings are PNG pictures and give no size, so the picture's own size is used.

The movie splits the text into pages on its own. Each line that holds only `[pagebreak]` starts a
new page, and a page that is full starts one too. Many vanilla books start with `[pagebreak]`, so
their page 0 is empty and the title is on page 1.

## The button bar

`Interface\bookmenu.swf` is the bar under the pages, drawn as the
[overlay movie](../rendering/swf-layer.md#overlay-movie). Its frame script calls
`BottomBar.InitExtensions`, which registers one callback, measured on the install:

| Call | What it does |
| --- | --- |
| `InitExtensions(platform, swapPS3)` | A root function: sets the button art |
| `ShowTakeButton(show, steal)` | Shows the take button, labelled `$Take`, or `$Steal` when `steal` is true |

For a book in the inventory the take button is hidden. For a book read where it lies it shows,
and Enter or E takes the book and closes the menu. Taking a book that someone owns is theft, by the
same rule as taking any item ([crime](crime.md)).

## The 3D book

In the game the book is a 3D model with the movie drawn on its pages.

### The model

The model is the `STAT` that the `BOOK` record's `INAM` (inventory art) names. A book without
`INAM` falls back to `Meshes\Clutter\Books\Book01\Character Assets\Book01.nif`, but the vanilla
archives hold no such file (checked on the install): their book models are under
`Book01\Character Assets` with other names, such as `JournalBasic.nif`, and under `Book02`. The
models are skinned, and their `BSBehaviorGraphExtraData` names the `Book01` or `Note01` behaviour
project. The model decides book or note: when any of the nodes `Base Page1` to `Base Page4` is
missing, the menu runs as a note. The
`BOOK` `DATA` type byte plays no part. In vanilla data, notes name statics such as
`Clutter\Books\Note01\Note01.nif`, and books name models under `Clutter\Books\Book01` and
`Book02`.

A note turns 1 page per step instead of 2, sits at the note distance, also takes up and down, and
plays `ITMNotePageTurn` on each turn.

### The pages

The page movie is `Book`, a second movie beside the menu's own `BookMenu`. The engine makes four
square render targets, one per page node, each as wide and high as the screen is high in pixels,
in 8-bit RGBA. Page node `Base Page<i+1>` shows target `i` as its colour texture. For each page
`i` from 0 to 3 the engine:

1. fills the target with the texture already on `Base Page1`, the blank paper;
2. calls `BookMenu.BookMenuInstance.ShowPageAtOffset(i)` on the movie;
3. draws the whole movie stage into one rectangle of the target.

The rectangle is the UV range of the node `PageText`, clamped to 0 to 1, times the target size.
Without a `PageText` node with UVs, the rectangle is the whole target. The engine draws all four
targets every frame, and stops at the first page node the model lacks.

`ShowPageAtOffset(i)` shows the movie's page `S + i`. `S` is a counter of its own, apart from
the left page number. The movie keeps 4 pages laid out; a page outside them leaves the target
blank. The engine never sets a start page, so the book opens on its first spread:

- `SetBookText` sets the left page to 0 and leaves `S` at 0.
- `TurnPage(d)` is valid when the new left page `L + d` is at least 0 and below the page count
  minus 1 for a book, or below the page count for a note.
- After a valid turn, `S` drops by 2 (1 for a note) when the new left page is below `S`, and
  rises by 2 (1 for a note) when the new left page is at `S + 4` or more for a book, `S + 1` or
  more for a note.
- `PrepForClose` sets `S` to the left page.

So for a book, which page each node shows:

| Moment | `S` | Base Page1, 2, 3, 4 | Spread in view |
| --- | --- | --- | --- |
| Just opened | 0 | 0, 1, 2, 3 | Base Page1 and 2: pages 0 and 1 |
| Forward from left page 0 | 0 | 0, 1, 2, 3 | Base Page3 and 4: pages 2 and 3 |
| Forward from left page 2 | 2 | 2, 3, 4, 5 | Base Page3 and 4: pages 4 and 5 |
| Back from left page 4 | 2 | 2, 3, 4, 5 | Base Page1 and 2: pages 2 and 3 |
| Back from left page 2 | 0 | 0, 1, 2, 3 | Base Page1 and 2: pages 0 and 1 |

A forward clip starts with the old spread on Base Page1 and 2 and ends on Base Page3 and 4,
which hold the new spread. A back clip runs the other way.

### Placement and lights

The book is not in the world. It sits in a separate interface scene, which has its own camera
and its own lights, and it draws in its own pass over the paused world. The world keeps drawing
behind it, without a blur or darkening, and the HUD switches to its `BookMode`.

The interface camera:

- sits at the origin and looks along -Y, with +Z up, so screen right is -X;
- is narrow: at distance 1 its half-width is `0.75 × tan(F × π / 1200)`, where `F` is the display
  field of view setting, 80 by default. That gives 0.159, about 18 degrees across. The world's
  field of view plays no part;
- has a half-height of the half-width times the screen height over its width;
- has its near plane at 15 and its far plane at 20480, and covers the whole screen.

Where the book rests:

- On the ray from the camera through the screen point (0.5, 0.445), with y down from the top.
- At a distance along that ray of 110 for a book and 90 for a note, times the screen width over
  its height. Example: at 16:9 the distance is 195.6, and the point is about (0, -195.6, 1.9).
- Because the distance grows with the screen's shape, the view is always 35.07 high at the
  book's distance. At 16:9 the open large book covers about 59% of the screen width and about
  two thirds of its height.
- A book, not a note, is moved back by its bounding centre, so the centre lands on the point.
  This shift is weighted in from 0 to 1 over the opening glide.
- The scale is 1 at rest.

How it turns:

- The turn comes from the model's `BSInvMarker` (the `INV` block): three angles in thousandths
  of a radian, about X, then Y, then Z. Each turns the other way from a plain rotation, and they
  combine as X times Y times Z. The vanilla book models hold (1570, 0, 3141).
- On top of that, in the scene frame, the book leans back 25 degrees about X. The pages face the
  camera, tipped 25 degrees up, and the top edge leans away, as on a lectern. The spine is on the
  left.
- A model without the marker gets a fixed turn that faces its pages to the camera, with no lean.

Two lights at fixed points of the interface scene light the book. They are not placed relative to
the book. Both have colour (0.98, 0.95, 0.83) times a dimmer, and radius 400:

| Light | Place | Dimmer |
| --- | --- | --- |
| 1 | (100, -350, 100): 350 ahead, 100 to the screen's left, 100 up, behind the book | 1.75 |
| 2 | (10, -75, 10): between the camera and the book | 1 |

### Animation

The engine plays no NIF controller sequence on the model. It sends behaviour graph events instead,
and the model's animation data sets how long each takes:

| Event | When |
| --- | --- |
| `Open` | The model is set up |
| `PageForward`, `PageBack` | `TurnPage` turned the page |
| `Close` | The menu closes, right after `PrepForClose` |

The engine sends only these four events and sets no graph variable; it only reads
`bPageFlipping`. The graph raises the rest itself, at the end of each clip:

```mermaid
stateDiagram-v2
    [*] --> BookClosed
    BookClosed --> BookOpen: Open
    BookOpen --> BookOpened: OpenStop
    BookOpened --> BookPageF: PageForward
    BookOpened --> BookPageB: PageBack
    BookPageF --> BookPageFStill: PageForwardStop
    BookPageB --> BookPageBStill: PageBackStop
    BookPageFStill --> BookPageF: PageForward
    BookPageFStill --> BookPageB: PageBack
    BookPageBStill --> BookPageF: PageForward
    BookPageBStill --> BookPageB: PageBack
    BookClose --> BookClosed: CloseOut
```

`Close` leads from any state to `BookClose`. `BookOpen`, `BookPageF`, and `BookPageB` share one
`BSIsActiveModifier` whose output is `bPageFlipping`, so it is true only while the open clip or a
page turn plays.

The engine moves the book itself:

- The model loads at the start pose. Read from a book in the world, the start is the fixed scene
  point (-23, -501, 60), with the world reference's own turn and scale. At 16:9 that is above the
  top edge of the screen. Read from the inventory or a container, the start is the inventory
  preview's transform.
- 5 frames after the model loads, the book glides from the start to its rest over 1 s. The place
  moves in a straight line, the turn takes the shorter way, the scale goes to 1, and the centring
  weight goes from 0 to 1.
- The ease is `0.5 × (1 − cos(π t))`, with `t` from 0 to 1. Example: at a quarter of the time,
  `t = 0.25`, the book has moved 0.146 of the way.
- A close asked for during the opening glide is dropped, and the menu stays open.
- On close the book glides from where it is back to the start place and turn over the same 1 s,
  its scale going back to the start scale. The menu closes when that glide ends.

```mermaid
flowchart TD
    Key[Back or forward input] --> Flip{Page flip running?}
    Flip -->|yes| Ignore[Ignore the input]
    Flip -->|no| Turn["TurnPage(±2 for a book, ±1 for a note)"]
    Turn --> Moved{Did TurnPage return true?}
    Moved -->|no| Stay[Nothing more]
    Moved -->|yes| Anim[Send PageForward or PageBack to the model]
    Anim --> Note{A note?}
    Note -->|yes| Sound[Play ITMNotePageTurn]
```

Back is `PrevPage`, `LeftEquip`, or left; forward is `NextPage`, `RightEquip`, or right. A note
also takes up for back and down for forward. Accept takes a book that lies in the world and closes
the menu; Cancel closes it. Neither works during a page flip, and Accept also needs the menu not
to be closing already. The page-turn path does not check the glide. On close the engine calls
`PrepForClose`, sends `Close`, then moves the book back.

A skill book teaches once, when its skill is one of the 18. The gain is 1 level, changed by the
`Adjust Book Skill Points` perk entry point, rounded down, at least 1. A skill at 100 gains
nothing, but the book is still used up.

A spell tome read from the inventory teaches its spell without opening the book menu. A new spell
plays `UISpellLearned`, shows the spell-added notice, and uses up one tome. A known spell shows the
already-known notice, plays no sound, and keeps the tome. A tome read from a container is removed
only for a new spell. The first read of any book marks it read and counts it for the stats
([general stats](statistics.md)).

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

## Differences from the game

- The `BOOK` record has a "Can't Be Taken" flag. The
  [CK wiki](https://ck.uesp.net/wiki/Book) marks it "Does not work?", so OpenSky ignores it
  until a test in the game shows what it does.
- A book without a model, such as one whose `INAM` names nothing, shows only the movie, drawn
  flat.
- The book always starts its glide at the world start point, (-23, -501, 60), with its rest
  turn and scale 1. The game starts a book from the inventory at the inventory preview's
  transform, and a book from the world with that reference's turn and scale.
- A carried book matches its quest text data by base, so two copies of one book share it.
