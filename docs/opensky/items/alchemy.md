---
type: Subsystem
title: Alchemy
description: "How OpenSky runs the alchemy lab: the skill boost rule, the made item, saved knowledge, and the lab menu."
tags: [engine, alchemy, crafting, inventory, perks]
---

# Alchemy

The game's rules are on [the Skyrim page](../../skyrim/items/alchemy.md).

OpenSky does not add Fortify Alchemy to the skill a second time, because Mod Alchemy Effectiveness
already carries it.

No plugin holds a made item, so it gets a FormID in mod index `0xFF` from `0xFF800000` up, and the
save keeps it in the `CPOT` chunk ([actor
chunks](../formats/save-actor-chunks.md#cpot-created-potions)). The chunk holds the name, the value,
and the effects. The item index takes the rest from the template record when it registers the item.

OpenSky saves the learnt ingredient effects in `INGK`.

That a staff is the weapon `sPoisonUnableToPoison` refuses is OpenSky's reading of the setting. The
save keeps a poison with its weapon copy in `ICPY`.

- The alchemy lab opens `craftingmenu.swf`, the movie the game uses for its crafting stations. It
  lists the carried ingredients.
- A brew takes its steps in the game's order. OpenSky first checks that every chosen ingredient is
  still there, so a brew that cannot finish gives no potion.
