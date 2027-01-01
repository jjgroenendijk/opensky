---
type: Subsystem
title: Item copies
description: How one copy of an item differs from its record - temper level, trapped soul, enchantment
  charge, and a made enchantment - and how a move carries it.
tags: [engine, inventory, crafting, enchanting, soul-gems]
---

# Item copies

The game's custom names and poisons are on [the Skyrim page](../../skyrim/items/item-copies.md).

An inventory counts items by base form ID. Some facts belong to one copy, not to the record:

| Fact | Set by | Read by |
| --- | --- | --- |
| Temper level | [Crafting](crafting.md) at a grindstone or workbench; `XHLP` of a placed item; the `COED` condition of a leveled entry | Weapon damage, armour rating, price |
| Trapped soul | [Soul trap](../magic/soul-trap.md) | Recharging and enchanting |
| Enchantment charge | A hit with an enchanted weapon | [Item enchantments](../magic/item-enchantments.md) |
| Made enchantment | [Enchanting](enchanting.md) | Item enchantments |
| Custom name | The enchanter's name field | The inventory rows and the item card |
| Poison and doses | [Alchemy](../../skyrim/items/alchemy.md#poison-on-a-weapon) | A landed weapon hit |
| Quest text data | The quest alias that bound the reference, before the pick-up | The text of a book, and the copy's name |
| Owner | `COED` of a container, carried, or leveled entry; `AddItem` of an owned reference; a theft; a drop by a trespasser | The stolen mark of a row, the vendor's refusal, an arrest, and the pick-up of a dropped copy |
| Reference and its count | A pick-up, or `AddItem` of the reference | `AddItem` and `RemoveItem` that name it; the condition function `GetInContainer` |
| Script key | `AddItem`, a pick-up, and the step that gives numbers | The scripts of the copy, [below](#scripts) |
| Chosen mark | A menu row action | The order below |

OpenSky keeps them per owner in one
component, apart from the counts: per item, a list of the copies that differ from the record.
Every copy past that list is plain. A reader takes only as many copies as the owner holds, so
a take or a drop needs no change to the list.

The owners from `COED` are derived with the baseline. The first change to a holder's copies stores
the whole list, and from then on the list is kept even when it is empty. Otherwise the owned copies
of an emptied chest would come back.

## Stolen copies

The owner on a copy is the theft mark. `InventoryRuntime.judgedInventory(of:)` asks the crime rules
about each owned copy and gives the inventory with its stolen counts. The menus, the vendor, the
gift list, and an arrest read that. So a new friend makes a cup read as free, and the mark stays.

Example: a chest that the player may use holds two free cups and one of a shopkeeper. Taking all
three is no theft. One cup reads as stolen in the inventory.

A stack also keeps a stolen count of its own. It covers goods whose owner no loaded plugin names.
A judged count replaces it for owned copies.

## Order

The list keeps the order in which the copies came, the newest last. A read sorts it best first: the
chosen copy, then higher temper, then a made enchantment, then a bigger soul. The other facts do not
count, and copies that tie keep their order. So a hit that spends charge does not move the equipped
role to another copy of the same weapon.

- An equip wears the best copy, because the equipped set names a base item, not a copy.
- A move takes plain copies first, then the separate ones, the newest first, and the worn one last
  ([the rule](../../skyrim/items/inventory-state.md#what-removeitem-accepts)). `ItemTakeOrder` holds
  this order, and the ones of a menu row and of a sale.

## Moves

Every move carries the copies it moves: a take, a drop into the world and the pick-up again, a
container, a gift, a trade, and a confiscation. A dropped Legendary sword is still Legendary
when picked up again, and a filled soul gem left in a chest is still filled.

A pick-up copies the quest display name of the reference onto the first copy, and a drop gives it
to the new reference. So two copies of one book, bound by two quests, each keep their own quest.

The first copy of a stack also names the reference the stack was, with its count. So a script can
move or remove what the player picked up. Example: a player with five lockpicks picks up three
more. `RemoveItem` with that reference takes three of the eight.

`ItemMoveOwners` says what a move does with the owners: keep them, clear them (a sale to a fence),
mark a theft, or name the holder (`RemoveAllItems` with `abKeepOwnership`). A container without an
owner names nobody. The
[rules](../../skyrim/items/inventory-state.md#what-removeitem-accepts) for gold, ammunition, and the
player's own things are in `InventoryRuntime.arriving`.

A drop of the whole stack brings the old reference back when it was made in play or its record is
persistent. A drop of a part makes a new reference. A returned placement whose record has an owner
gets the owner `ItemOwner.nobody` when the copy has none, so the record's owner does not count.

The save keeps the levels in `TMPR` and the whole copy in `ICPY`
([save chunks](../formats/save-actor-chunks.md)).

## Scripts

`ItemCopy.script` is the key that the script instances of the copy go by, so it plays the part of
the game's item number. A move carries the key, and the instances need no change. The units of one
stack share a key.

- `InventoryRuntime.scripted` gives a key at `AddItem`, and `addScriptsToItems(of:)` is the step that
  gives the other units theirs. The script layer runs that step for a holder when its cell attaches,
  when it is enabled, and after a load.
- A pick-up of a persistent reference or of one made in play keeps the key of that reference. Any
  other placed item can come back at a cell reset, so its instances move to a new key.
- A drop makes the new reference under the key of the copy. When that key names a plugin's record,
  the instances move to the key of the new reference.

`ItemScriptMove` compares the lists before and after each write in the journal. It says which copy
came, went, or changed its holder, and `PapyrusWorldStateBridge.ItemScripts` starts, moves, and ends
the instances from it and sends their events.

## Outfit marks

`ItemCopy.outfit` names the `OTFT` that made the copy. The copies of plugin data carry it too: the
pieces of an actor's default and sleep outfit are marked before the actor is touched. The mark
travels with a copy, and it splits no menu row.

## Names and poisons

OpenSky keeps both on the copy. The inventory, its favourites tab, and the container and barter
lists show one row per kind of copy (two copies that differ only in their reference are one kind),
best first, with the copy's name and value. The best copy's row holds the equipped mark. An action
on a row acts on that row's copy: OpenSky marks the copy chosen, so an equip wears it, and a move
takes that copy first. The mark leaves the copy when it moves.

`InventoryItemCards.shownName` builds the name of one copy: the quest's name, else a custom name,
else the record's name, and then the quality word of a tempered copy, such as "Iron Sword (Fine)".
The menus take it as a `naming` argument, so the rows and the card always agree. The enchanter's
list shows the name of the best copy. The prompt of a lying item uses the same rules.
