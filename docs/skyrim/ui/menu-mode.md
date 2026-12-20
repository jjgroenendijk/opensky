---
type: Game Behaviour
title: Menu mode
description: What the game does when a menu opens: the pause per menu, which menu movies hit test the
  cursor, and the exceptions to the zero time step.
tags: [engine, ui, input, menu, simulation]
---

# Menu mode

When a menu opens in Skyrim, input stops moving the camera, the world freezes, and the frozen frame
keeps drawing with the menu on top.

## Pause per menu

Most menus pause the world. The [dialogue menu](dialogue-menu.md) does not: it takes input while the
world keeps running, because the voice, the speaker turning, and lip sync all run on the world
clock.

## Input switch

Some menu movies hit test the cursor themselves: the row under it highlights, and a click picks that
row. A click outside every row does nothing. These are the main menu, the race menu, the message
box, and the sleep and wait, training, book, tutorial, magic, gift, crafting, text entry, and
Creation Club menus.

## World pause

The game has exceptions to the zero step. The race menu steps the player's behaviour graphs on
the real frame time ([race menu](race-menu.md#the-player-while-the-menu-is-open)). The world
map camera's zoom and the script fader also run on the real frame time while paused.
Behaviour described from `SkyrimSE.exe` (SHA-256 `846efccf…402f`), through a clean-room read.
