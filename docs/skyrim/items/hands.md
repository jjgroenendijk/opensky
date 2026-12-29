---
type: Game Behaviour
title: Which hand gets an item
description: The hand a scroll, a spell, or a weapon goes to, what it replaces, and which copy leaves.
tags: [inventory, equipment, magic, ui]
---

# Which hand gets an item

A menu row or a hotkey can put a scroll, a spell, or a weapon into the left hand, the right hand, or
both. The equip slot of the item (`ETYP`) says which hands it can take
([hand occupancy](inventory-equipment.md#hand-occupancy)). In the install, 90 scrolls have the slot
`EitherHand` and 14 have `BothHands`. The 14 are the master spells, such as Blizzard and Dead
Thrall.

"Filled" means here that a hand holds a weapon, a shield, a torch, a spell, or a scroll.

## The hand of each input

| Input | `EitherHand` | `BothHands` |
| --- | --- | --- |
| Activate, or Enter | The default hand | Both hands |
| Right attack button (left mouse button) | Right hand | Both hands |
| Left attack button (right mouse button) | Left hand | Both hands |

A mouse press on a row counts as the attack button it is bound to, and not as Activate. When the
player rebinds the attack buttons, the menus follow.

The default hand of a scroll or a spell is the left hand. There is one exception: when the left hand
is filled and the right hand is empty, it is the right hand. So a scroll goes left when both hands
are empty, and also when both are filled. The default hand of a weapon is the right hand.

A copy with the "cannot be equipped" mark is refused with a notice and the cancel sound. A scroll
that a quest holds is refused too, with the notice for quest items.

## An item that is already readied

For a scroll with the slot `EitherHand`:

| Where it is | Activate | Right attack button | Left attack button |
| --- | --- | --- | --- |
| Right hand, one copy | Taken off | Taken off | It moves to the left hand |
| Right hand, more copies | Taken off | Taken off | A second copy goes into the left hand |
| Left hand, one copy | Taken off | It moves to the right hand | Taken off |
| Left hand, more copies | Taken off | A second copy goes into the right hand | Taken off |
| Both hands, two copies | Both are taken off | Only the right one is taken off | Only the left one is taken off |

One copy of such a scroll is never in both hands. A scroll with the slot `BothHands` needs only one
copy for both hands, and every input takes it off.

## What it replaces

Everything whose slot overlaps the new slot is taken off first. An item stays in the inventory, and
a spell is only no longer readied. When a two-handed item is replaced in one hand, the other hand is
free too. Drawn hands stay drawn, and sheathed hands stay sheathed.

The player has one more rule, which NPCs do not have. When something fills both hands, such as a
greatsword or a Blizzard scroll, the game remembers what the left and the right hand held:

- When the item for both hands is taken off, both remembered things come back.
- When an item for one hand replaces it, only the remembered thing of the other hand comes back.
- An item comes back only if the player still has a copy that is not worn. A spell comes back
  directly.
- After that the memory is empty. When one item for both hands replaces another, nothing from the
  first one is remembered.

Example: the player holds a sword and a shield and readies a Blizzard scroll. When the scroll is
taken off, the sword and the shield are back in their hands.

## When a copy leaves

Each worn copy knows its hand. When that copy leaves the inventory, its hand is emptied. For an item
in both hands, both are emptied and the remembered things come back.

A drop, a sale, a transfer, and the script function `RemoveItem` choose the copy in the same way.
Copies that are not worn go first. When there are not enough, the copies go in the order of the
item's copy list, worn ones too. The copy that was readied last is the first one in that list.

| Copies | Removed | Result |
| --- | --- | --- |
| One in a hand | One | The hand is empty |
| One in a hand, more in the bag | One | The hand keeps its copy |
| One in each hand | One | The hand that was readied last is empty |
| One in each hand | Both | Both hands are empty |

A cast scroll follows [its own table](../combat/npc-casting.md#staffs-and-scrolls).

## Hotkeys and the favourites menu

A hotkey names no hand:

| The scroll | What the hotkey does |
| --- | --- |
| Not readied | It goes to the default hand |
| In one hand | It is taken off. Only a weapon puts a second copy into the other hand |
| One copy in each hand | Nothing |
| In both hands, one copy | It is taken off |

The favourites menu uses the same hands and tables as the inventory menu. Accept names no hand, and
each mouse button names its own.

A readied scroll shows the plain equip icon in the menus, in the left hand, the right hand, and both.
