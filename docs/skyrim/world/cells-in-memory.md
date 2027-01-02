---
type: Game Behaviour
title: Cells in memory
description: "How many exterior and interior cells the game keeps in memory, which cell leaves first, and what a walk, a door, a fast travel, or a MoveTo does to the cells and their actors."
tags: [engine, world, streaming, actors]
---

# Cells in memory

A cell that leaves the [grid](cell-streaming.md#the-desired-grid) round the player is only detached
at first. It stays in memory, and it unloads later.

## The two lists

| List | Cells in memory | Smallest number allowed |
| --- | --- | --- |
| Exterior, one list for all worldspaces | 36, from the game's default INI file | grid × (grid + 2) + 1, so 36 for a grid of 5 and 64 for a grid of 7 |
| Interior | 3, the built-in value | 1 |

The attached cells count too. With a grid of 5 by 5 there are 11 more exterior cells. The interior
the player is in is one of the 3.

The order decides which cell leaves:

1. The attached cells are in front.
2. A cell that detaches goes directly behind them.
3. A cell that is loaded, loaded ahead, or attached again goes to the front.
4. The last cell leaves first. It is the one that was not attached or loaded for the longest time.
   The distance plays no part.

The trim happens at once: when a new cell enters a full list, the last cell unloads in the same
step. Cells loaded ahead count too. The game starts to load the next row when the player steps over
a cell border. The grid itself moves when the player is more than 4096 units from the centre of the
old centre cell, so 2048 units into the next cell. When the computer is low on memory, the game can
also unload cells one by one from the end.

Example (inferred): the player walks straight on with a grid of 5 by 5, and each step detaches 5
cells. Of one detached row, 4 cells unload when the player enters the second cell after that, and
the fifth unloads at the third.

## Moves of the player

One test decides for each move to an exterior place: is the cell of the target in memory?

```mermaid
flowchart TD
    M[Move to an exterior place] --> Q{Target cell in memory?}
    Q -- no --> D[All cells detach] --> P[The exterior and the interior list unload,<br/>in the same move]
    Q -- yes --> K[Cells outside the new grid detach<br/>and stay in the list]
```

| Move | Actor left behind |
| --- | --- |
| Walk away | Middle-high at the detach. Low when its cell leaves the list |
| Door into an interior | Middle-high, and it stays there: nothing pushes exterior cells out while the player is inside |
| Interior to an exterior place near the old one | The target is in memory, so an actor in the interior goes to Middle-high |
| Interior to a far place, a fast travel, or another worldspace | Normally the target is not in memory: Middle-high, then Low in the same move |
| `MoveTo` on the player | As a fast travel for an exterior target, as a door for an interior target |

The persistent cell of the old worldspace always unloads on a change of worldspace. A new interior
pushes out the last one of a full interior list.

The detach is always the first step, while the actors still have their bodies. So an actor passes
through the Middle-high [process level](../ai/ai-process-levels.md) even when its cell unloads in
the same move. That matters for a [corpse that is getting up](../magic/raising-a-corpse.md).
