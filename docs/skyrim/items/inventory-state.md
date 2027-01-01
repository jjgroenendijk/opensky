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

Scrolls and spells go into the left hand too, and two copies of one scroll can fill both hands. The
hand of each input, and which copy leaves on a removal, are on their [own page](hands.md).

## Script item natives

Papyrus scripts change inventories through `AddItem`, `RemoveItem`, `RemoveAllItems`,
`GetItemCount`, `EquipItem`, `UnequipItem`, and `SetOutfit`.

A change to the player shows a HUD notice unless the call passes `abSilent` (`AddSpell` passes
`abVerbose = false` instead). The words come from `sAddItemtoInventory`,
`sRemoveItemfromInventory`, `sEquipItemOnPlayer`, `sUnequipItemOnPlayer`, and
`sAddItemtoSpellList`. A change to an NPC shows nothing.

Scripts read equipment through `IsEquipped`, `GetEquippedWeapon`, and `GetEquippedShield`,
and take everything off with `UnequipAll`. `UnequipItemSlot(aiSlot)` takes off every worn item
that covers biped slot `aiSlot`, 30 to 61; a slot outside that range fails.
`Form.GetGoldValue` answers the item's `DATA` value.

`ObjectReference.DropObject` works with every holder and returns the new reference. It writes an
error to the script log and returns None in three cases: a None holder, a None object, and an object
of a kind that can have no world object. An item whose record names no model still
[leaves its holder](dropped-items.md#an-item-with-no-model). Where the object lands is on the
[dropped items](dropped-items.md) page.

- `EquipItem` gives the actor one copy first when it holds none. This is the one place an item is
  equipped "from nowhere". The opening relies on it: stage 10 of `MQ101` removes all the player's
  items, then equips the prisoner clothes.
- `EquipItem` on an item that is already worn changes only the lock. Otherwise it takes a plain copy
  first, and then the first separate copy that is not worn. A plain copy has
  [no script instance](../scripting/script-lifetime.md#stacks), so no script on the item hears
  `OnEquipped`. The script log errors are "Cannot equip a None item" and "has no 3d and cannot be
  equipped".
- `RemoveAllItems` has [rules of its own](#what-removeallitems-does).

### What AddItem accepts

| Argument | What goes in |
| --- | --- |
| `None` | Nothing; the call is an error |
| A base form | `count` new copies |
| A placed reference | That reference with its whole stack; the count becomes 1 with a warning |
| A form list | `count` of each form in it that can be carried |
| A leveled item | What the list gives at the container's level |

- A placed reference leaves the world, or the container it was in. When it is already in the target,
  nothing happens. It keeps its owner, enchantment, charge, health, poison, custom name, and quest
  item status. The owner is dropped only when the owner is the player and the target is the player.
- In a form list, nested form lists, references, and forms made in play are skipped without a
  message. A leveled item inside a form list is not rolled: the list record itself goes in as a raw
  entry, which is no real item. A count of 0 adds nothing.
- `AddItem` makes no theft: no crime, no alarm, and no "items stolen" count. The owner stays as a
  mark on the copy ([owners](item-copies.md#owners)).
- A leveled item with "calculate for each item" is rolled `count` times. Without it there is one
  roll, and each amount is multiplied by `count`. "Use all" gives every entry. An entry's
  [owner data](../formats/leveled-lists.md#owner-data) stays on the item.

Example: a stack of 5 arrows owned by a shopkeeper lies on a counter. `Chest.AddItem(ArrowRef, 3)`
moves all 5 arrows into the chest, and they still belong to the shopkeeper. `Chest.AddItem(GemList,
2)`, with a ruby and an emerald in the list, adds 2 rubies and 2 emeralds.

### What RemoveItem accepts

- A placed reference: the count becomes 1 with a warning. Only the stack that came from that
  reference goes. When the container has none, nothing happens.
- A form list: up to `count` of each form in it.
- A leveled item: from a container, up to `count` of what that same leveled entry put there, when
  the container's record names the list. When the list made several types, only the last one found
  goes. From an actor the call is refused.
- A base form: plain copies go first. Then come the separate copies, the newest first. For the
  player, a worn copy is passed over while there are enough other copies. Otherwise it is unequipped
  and taken. A drop by base form and a crafting recipe use the same order.
- A menu has [its own rule](#the-copy-a-menu-takes).

Items that move to another container keep their owner, enchantment, and quest item status. Gold
keeps its owner too. Arrows and bolts (`AMMO`) that move to the player lose their owner. A copy that
the player's own base record owns loses its owner when it enters the player's inventory. Without
another container the items are destroyed.

Nothing cleans the owners of the player's gold later. Gold [stolen from a
container](../crime/bounty.md#what-is-a-theft) or a pocket gets no owner, but loose gold stolen from
the world does. A pick-up of free gold, or of the player's own, clears its owner.

One move sends `OnContainerChanged` on the item, then `OnItemRemoved` on the old container, then
`OnItemAdded` on the new one. When the items are destroyed, only the container's `OnItemRemoved` is
sent.

### The copy a menu takes

The barter menu, the container menu (give and take), and a drop from the inventory menu share one
rule:

1. The first, newest copy of the chosen row goes, before the plain units, when it holds at least the
   amount. The number of a [scripted item](../scripting/script-lifetime.md#a-scripted-item) does not
   split a row.
2. When that copy is smaller, or is worn while the row has more units, the order of a base form
   counts instead.
3. A worn copy that is needed is unequipped first. Only a take from another container leaves that to
   the move itself.

Some items are refused:

| Action | Refused | Message |
| --- | --- | --- |
| Drop | A quest item | `sDropQuestItemWarning`, "Quest Items cannot be removed from your Inventory." |
| Drop | A key. This test comes second | `sNoKeyDropWarning`, "You cannot drop keys." |
| Give to a container or an actor | A quest item. Keys can be given | `sDropQuestItemWarning` |
| Barter | Quest items and items that cannot be sold are not in the list | None |

A quest item can be given when the receiver itself fills a "Quest Object" alias of the same quest.

Example: a row holds a numbered ring and 2 plain rings. Giving 1 takes the numbered ring. Giving 2
takes the 2 plain rings, because the numbered copy holds only 1.

### What RemoveAllItems does

It moves everything the holder has, worn outfit pieces too. Without a target the items are
destroyed. These items stay:

- an item that is not playable;
- a bound weapon that an NPC was given later;
- a worn item that a script locked on;
- the player's [quest items](../ui/inventory-menu.md#quest-items) that it was given, unless a quest
  object alias of the same quest holds the target. An NPC and a container always lose theirs.

The game never reads `abRemoveQuestItems`.

`abKeepOwnership` true gives each moved item without an owner the holder as its owner, or the owner
of the holder's reference when that has one. Gold gets none. With false no owner is added. Owners
that are already on the items stay in both cases.

A plain outfit piece loses the mark of its outfit. An NPC near the player looks naked at once. The
call does not run the [gear routine](inventory-equipment.md#when-the-routine-runs), and the NPC does
not take its best remaining weapon. The next run of the routine gives the whole outfit again when no
marked piece is left. A locked marked piece that stays prevents that.

Example: a script empties a guard into a chest. The guard stands there without clothes. After its
cell loads again, it wears a new uniform, and the old one is still in the chest.

### Forms that are no item

| Call | Form | Result |
| --- | --- | --- |
| `AddItem` | One that can never be placed, such as a spell or a faction | Script log: "cannot be added to an object's inventory" |
| `AddItem` | One that can be placed but is no item, such as a static | No message; a raw entry goes in. Inside a form list it is skipped |
| `AddItem` | A placed reference whose base cannot be carried | Script log: "cannot be put into a container" |
| `RemoveItem` | Any form that is no item | Script log: "is not a valid inventory item" or "is not a valid inventory item or form list" |
| `RemoveItem` | `None` | Script log: "None is not a valid inventory item" |
| `AddItem` | `None` | Script log: "Cannot add a None item to a container" |

### Outfits

The game keeps
a set outfit: a save stores it on the actor base as `CHANGE_NPC_DEFAULT_OUTFIT`
(<https://en.uesp.net/wiki/Skyrim_Mod:NPC_ChangeForm>).

An outfit puts a mark on each copy it makes. The mark names the outfit. `SetOutfit` works by it:

1. The same outfit as now changes nothing. `None` is an error.
2. Every copy with the old outfit's mark is destroyed, with its unequip events and `OnItemRemoved`.
   A copy of the same armour that came another way has no mark and stays. A piece the player took
   stays with the player.
3. The default and the sleep outfit are made anew at the actor's level, and leveled entries are
   rolled again. The new pieces send no `OnItemAdded` and have no owner.
4. Every copy with the new mark is equipped, each with its events, unless the actor is disabled.

Other actors with the same base use the new outfit when they next choose one.

With `abSleepOutfit` set, the outfit is stored as the sleep outfit, and the same steps put its
pieces on at once. The Creation Kit wiki says the Sleep Outfit field is "Not used"
(<https://ck.uesp.net/wiki/Inventory_Tab>), and that the package flag that wore it "was removed from
the final game" (<https://ck.uesp.net/wiki/Package_Flags>). A save still stores it
(`CHANGE_NPC_SLEEP_OUTFIT`).

The default outfit goes back on the next time the game chooses the actor's gear. That choice takes
everything off, puts the default outfit on, and then picks the other gear. It never picks the sleep
outfit. Waking up, the time of day, and the end of a package do not start it. These do:

- the body of a living actor is built again, such as when its cell loads;
- a script's `AddItem` gives an NPC armour, a weapon, ammunition, or a light;
- a script's `RemoveItem` takes a worn item;
- armour, or a weapon that is not bound, passes between the player and a teammate;
- the actor or its inventory resets;
- a package step that dresses or equips the actor, or the start of a fight after an equip that had
  to wait.

A loaded actor changes at its next body update, and a far actor at once. A disabled actor is not
dressed. `SetOutfit` with the present default outfit does nothing, so it cannot end the sleep
outfit.
