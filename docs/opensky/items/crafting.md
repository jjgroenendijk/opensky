---
type: Subsystem
title: Crafting
description: How a crafting station opens a session, how a recipe gets its verdict, what a craft writes, and how OpenSky keeps tempering quality per copy.
tags: [engine, crafting, inventory, conditions]
---

# Crafting

The game's rules are on [the Skyrim page](../../skyrim/items/crafting.md).

Using a crafting station opens a crafting session. The session lists the recipes the station
offers, says for each one whether the player can make it, and makes one on request. The session
has no UI of its own, like a container session.

The use key raises a crafting activation event beside the plain interaction event. The
inventory coordinator opens the session on it. Opening a new session closes the old one.

## Item identities

The recipe store covers the whole load order, and its links are `(plugin, object)` pairs. The
inventory keys items by the raw FormIDs of the plugin the item index was built from, which is
`Skyrim.esm` today. The session converts each link into that plugin's FormID through its
master list. A link into a plugin the item plugin does not list cannot be held, so the recipe
reads `item not loaded`.

## The verdict

A verdict has three parts, checked every time the session is read:

| part | meaning |
| --- | --- |
| conditions | the name of the first function whose OR group is false |
| components | each item the player holds too few of, with held and needed counts |
| unresolved | a component or the created object outside the item index |

Repeated components of one item add up before the check. The conditions run with the player
as subject. `GetItemCount` reads the player's inventory, and the rest read the live condition
context of the session. A function the evaluator does not know makes its group false, so the
verdict names it by its index. `GetVMQuestVariable` is known: it reads a quest script's variable.

## What a craft writes

A craft removes every component and adds the created object at its `NAM1` count (one when
absent). Both happen in one inventory write, so a failed step writes nothing. A recipe that is
not eligible is refused before anything changes.

Plain copies of a component go first. A copy with extra data, such as a stolen mark or a temper,
goes only when no plain copy is left. A worn copy goes last of all, and OpenSky takes the best copy
as the worn one. The made item is clean, also when a stolen part was used. The same rule applies to
tempering parts and alchemy ingredients.

## Tempering

The station lists one row per recipe whose item the player holds. A temper raises one held copy
to the best quality the skill reaches. It picks the lowest copy below that quality.

Without a string table the UESP names of the quality levels stay. A level past the sixth reads
as the sixth name with the extra levels, such as `Legendary +1`.

Quality is stored per copy, apart from the item counts, in the owner's
[item copies](item-copies.md). The save keeps the levels in the `TMPR` chunk
([save chunks](../formats/save-actor-chunks.md)).

The player's weapon damage adds the bonus of the best held copy, because the equipped set
names a base item, not a copy. In the same way, the armour step of combat adds the bonus of the
best worn copy to its rating ([combat](../combat/loop.md)).

Quality belongs to the copy. Every move carries the levels of the copies it moves: a take, a
drop into the world and the pick-up again, a container, a gift, and a trade. The lowest copies
leave first, so the owner keeps the best one, which an equip wears. A merchant prices a tempered
copy at the UESP value multiplier `1 + level / 6`. A [cell reset](../world/cell-reset.md) of a
container clears the quality of the copies it held, because its contents go back to the
plugin's.

A tempering bench lists every held item that has a recipe, even when its conditions fail, so the
player can see why it cannot be improved. A forge still hides a recipe whose conditions fail.
Which condition the game checks first is OpenSky's reading.

The menu is on [the crafting menu page](../ui/crafting-menu.md).
