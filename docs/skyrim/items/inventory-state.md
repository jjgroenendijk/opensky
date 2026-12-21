---
type: Game Behaviour
title: Inventory state
description: The left hand, the gold item, and what the game does for the Papyrus item natives and outfits.
tags: [engine, inventory, equipment, runtime-state, save-state]
---

# Inventory state

Gold is an ordinary stack of an ordinary `MISC` record. The default is `Gold001`
(`Skyrim.esm:0000000F`, value 1, weight 0), confirmed in the install.

## The left hand

A one-handed weapon can go into the left hand. In the game the player does this with the left
attack button in an item menu: the install's `controlmap.txt` binds `LeftEquip` to the same button
as `Left Attack/Block`. UESP calls a weapon in each hand dual wielding
(<https://en.uesp.net/wiki/Skyrim:Block>).

## Script item natives

Papyrus scripts change inventories through `AddItem`, `RemoveItem`, `RemoveAllItems`,
`GetItemCount`, `EquipItem`, `UnequipItem`, and `SetOutfit`. The behaviour follows the Creation Kit
The behaviour follows the Creation Kit wiki pages for `ObjectReference Script` and `Actor Script`.

A change to the player shows a HUD notice unless the call passes `abSilent` (`AddSpell` passes
`abVerbose = false` instead). The words come from `sAddItemtoInventory`,
`sRemoveItemfromInventory`, `sEquipItemOnPlayer`, `sUnequipItemOnPlayer`, and
`sAddItemtoSpellList`. The wiki pages do not give the full line. A change to an NPC
shows nothing, as the `AddSpell` page states for spells.

Scripts read equipment through `IsEquipped`, `GetEquippedWeapon`, and `GetEquippedShield`,
and take everything off with `UnequipAll`. `UnequipItemSlot(aiSlot)` takes off every worn item
that covers biped slot `aiSlot`, 30 to 61; a slot outside that range fails.
`Form.GetGoldValue` answers the item's `DATA` value.

`ObjectReference.DropObject` works with every holder and returns the new reference. It writes an
error to the script log and returns None in three cases: a None holder, a None object, and an
object with no model. Where the object lands is on the [dropped items](dropped-items.md) page.

- `EquipItem` gives the actor one copy first when it holds none. This is the one place an item is
  equipped "from nowhere". The wiki page says the game does the same, and the opening relies on
  it: stage 10 of `MQ101` removes all the player's items, then equips the prisoner clothes.
- `RemoveAllItems` keeps [quest items](../ui/inventory-menu.md#quest-items) unless
  `abRemoveQuestItems` is true.

The game keeps
a set outfit: a save stores it on the actor base as `CHANGE_NPC_DEFAULT_OUTFIT`
(<https://en.uesp.net/wiki/Skyrim_Mod:NPC_ChangeForm>).

With `abSleepOutfit` set, the outfit is stored as the sleep outfit and nothing is worn. The Creation
Kit wiki says the Ssleep Outfit field is "Not used" (<https://ck.uesp.net/wiki/Inventory_Tab>), and
that the package flag that wore it "was removed from the final game"
(<https://ck.uesp.net/wiki/Package_Flags>). A save still stores it (`CHANGE_NPC_SLEEP_OUTFIT`).
