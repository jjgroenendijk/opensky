---
type: Subsystem
title: Control map in OpenSky
description: How OpenSky reads controlmap.txt and routes input to menus and gameplay.
tags: [format, input, controls, ui]
---

# Control map in OpenSky

The file layout is on [the Skyrim page](../../skyrim/formats/controlmap.md).
OpenSky reads it for the default keys and never writes it.

## Input handling

- The free-fly camera adds Fly Up (X) and Fly Down (V) in an OpenSky context.
- While the map is open, its `Map Menu` keys win over `Menu Mode`: P places the custom
  marker, L switches the view, J opens the journal, and E puts the view back on the player.
- A menu reads `Accept`, `Cancel`, `Up`, `Down`, `Left`, and `Right` from `Menu Mode`, and
  `XButton` from `Item Menus`, which points at Ready Weapon. The race menu's Done key is
  `XButton`. `YButton` points at Toggle POV, F, and marks a favourite.
- Jump also reaches a menu, because the skills menu makes a skill legendary with it. No
  menu event in the file names Jump.
- A remap is stored in OpenSky's own settings file by `context|event`. A key taken by
  another event in the same context swaps with it, so no event is left without a key.
- `Shout` (Z by default) is held like Block: a tap shouts one word, a longer hold more
  ([shouts](../magic/shouts.md)).
- `Hotkey1` to `Hotkey8` in the gameplay context reach the inventory favourites, keys 1 to 8 by
  default. The inventory menu marks a favourite with F ([inventory menu](inventory-menu.md#favourites-and-hotkeys)).
