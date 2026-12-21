---
type: Subsystem
title: Skills menu
description: How OpenSky builds the skills menu: its model, pages and keys, and the bridges to the game's movies.
tags: [engine, menus, progression, perks, swf]
---

# Skills menu

The game's menu is described on [the Skyrim page](../../skyrim/ui/skills-menu.md).

The menu has three parts:

- A pure model holds the page and the selection.
- A coordinator on the menu stack carries out the spends through the progression module.
- Two movie bridges send the model to the game's movies.

## Pages

| Page | Shown when | Keys |
| --- | --- | --- |
| Level up | An attribute pick is owed | Left and right pick Magicka, Health, or Stamina; accept spends the pick; cancel does nothing, so the menu stays until the pick is made |
| Skills | No pick is owed | Left and right turn the ring; up or accept opens the tree |
| Perks | A tree is open | Arrows move between boxes on the grid; accept asks before it buys the next rank; down from the lowest box or cancel goes back |
| Perk question | Accept was pressed on a box the player can buy | `sStatsPerkConfirm`, a yes or no question; yes buys the rank |
| Legendary | Jump was pressed on a skill at 100 | `sLegendaryResetConfirm`, then `sLegendaryResetSecondConfirm` (both set by `Update.esm`); yes to both makes the skill legendary |

In the tree, "up" picks the nearest box above. Sideways distance counts twice, so up follows a
branch before it jumps to a neighbour.

## Legendary key

OpenSky sends a `yButton` menu event when Jump is pressed in a menu.

The engine model owns the keyboard selection. It moves the movie's focus to the matching
button, and a click on a button makes the same pick as the accept key.

OpenSky asks each skills menu question, the legendary ones too, in the engine's message
box over the menu. A click on a level-up button asks as the accept key does.

### The perk sky

OpenSky draws the perk stars, their lines, and the sky too: the [perk sky](perk-sky.md) page has the
meshes, the layout, and the camera.

The legendary counts are saved in their own `PLGD` chunk beside `PLVL`
([save chunks](../formats/save.md#chunks)). `PLVL` entries carry no length, so a new
field there would break older readers.

## Commands

- `openskycli swf action-list --movie statsmenu.swf` lists the code of the stats movie.
