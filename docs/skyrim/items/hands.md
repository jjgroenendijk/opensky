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

Most one-handed weapons and staves have the slot `RightHand`. They can go into the left hand only
because the race has the flag for two weapons (`0x40000000`, [race data](../formats/race-data.md)).
For a race without the flag, both attack buttons act as Activate for these weapons. A weapon with the
slot `EitherHand` does not need the flag.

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

## Refusals

Two tests can refuse the press. They are the same for every input, a hotkey and the favourites menu
included, and they hold only for the player.

**A copy with the "cannot be equipped" mark.** One marked copy refuses the whole row, and nothing in
the hands changes. The cancel sound plays. The notice is `sCantUnequipGeneric` when a copy is
readied, and `sCantEquipGeneric` when none is. These things set the mark:

- the script function `EquipItem` with "prevent removal", such as for the Ring of Hircine;
- a bound weapon, so the player cannot take it off in a menu;
- an outfit that the game puts on an actor;
- the console commands that ready an item or take it off, with their "lock" option.

The script function `UnequipItem` clears it, and so does every route that takes the item off. The
"prevent equip" option of `UnequipItem` does not set the mark. So in normal play the mark is on
readied items only.

**A scroll that a quest holds.** The notice is `sNoEatQuestItem`, without a sound. The game tests the
first copy in the item's copy list, and plain copies are not in that list. So a quest copy beside
plain copies refuses the scroll. When one copy is in a hand and a second one goes into the other
hand, the test does not run. The test comes late: what filled the hand has already been taken off.

A weapon, armour, or a torch that a quest holds is readied as usual. Arrows and bolts that a quest
holds are refused without a notice.

## An item that is already readied

### Scrolls, one-handed weapons, and staves

For a scroll with the slot `EitherHand`, a one-handed weapon, and a staff:

| Where it is | Activate | Right attack button | Left attack button |
| --- | --- | --- | --- |
| Right hand, one copy | Taken off | Taken off | It moves to the left hand |
| Right hand, more copies | Taken off | Taken off | A second copy goes into the left hand |
| Left hand, one copy | Taken off | It moves to the right hand | Taken off |
| Left hand, more copies | Taken off | A second copy goes into the right hand | Taken off |
| Both hands, two copies | Both are taken off | Only the right one is taken off | Only the left one is taken off |

One copy of such an item is never in both hands. A scroll with the slot `BothHands` needs only one
copy for both hands, and every input takes it off.

### Two-handed weapons, shields, and torches

Every input takes off a readied two-handed weapon, bow, crossbow, shield, or torch. When it is not
readied, every input puts it in its own place: both hands, or the left hand for a shield or a torch.

### Spells

The game first picks the hand: an attack button names its own, and Accept uses the default hand. When
the spell is already in that hand, it is taken off there. When it is not, it goes into that hand, and
the same spell in the other hand stays. For a spell with the slot `EitherHand` this gives:

| Where it is | Accept | Right attack button | Left attack button |
| --- | --- | --- | --- |
| Left hand, right hand empty | Goes into the right hand too | Goes into the right hand too | Taken off |
| Left hand, right hand filled with something else | Taken off | Goes into the right hand too | Taken off |
| Right hand only | Goes into the left hand too | Taken off | Goes into the left hand too |
| Both hands | Only the left one is taken off | Only the right one is taken off | Only the left one is taken off |

No press takes the spell out of both hands at once. Every input takes off a spell with the slot
`BothHands`. One press readies a shout or a power, and the next press takes it off.

## What it replaces

Everything whose slot overlaps the new slot is taken off first. An item stays in the inventory, and
a spell is only no longer readied. When a two-handed item is replaced in one hand, the other hand is
free too. Drawn hands stay drawn, and sheathed hands stay sheathed.

The player has one more rule, which NPCs do not have. When something fills both hands, such as a
greatsword or a Blizzard scroll, the game remembers what the left and the right hand held:

- When the item for both hands is taken off, both remembered things come back.
- When an item for one hand replaces it, only the remembered thing of the other hand comes back. A
  shield is different, see below.
- An item comes back only if the player still has a copy that is not worn. A spell comes back
  directly.
- After that the memory is empty.
- An item that fills both hands is never remembered itself. When one replaces another, the older
  memory stays.

Example: the player holds a sword and a shield and readies a Blizzard scroll. When the scroll is
taken off, the sword and the shield are back in their hands. When the player readies a greatsword and
then a battleaxe, the sword and the shield also come back when the battleaxe is taken off.

The memory holds one form for each hand, and not which copy it was. So another copy of the same sword
can come back. A weapon, a shield, a torch, a scroll, and a spell all count. The memory is kept in
the save. A new game starts with an empty memory. The werewolf and the vampire lord put it aside
with the readied spells, and it comes back when the player changes back.

**A shield.** Its equip slot is `Shield`, and not `LeftHand`. When a shield replaces an item for both
hands, the game takes the remembered *left* thing and puts it into the left hand. The right hand
stays empty, and the memory is empty afterwards. When the left thing is the same shield and the player
has one copy, nothing more happens.

### What fills and uses the memory

| Route | Effect |
| --- | --- |
| Menus, favourites, hotkeys | Fill and use it |
| Script `EquipItem`, `EquipSpell` | An item for both hands fills it, and an item for one hand uses it |
| Script `UnequipItem`, `UnequipSpell` | Both things come back when the item filled both hands |
| Script `UnequipAll` | Empties it first, so nothing comes back |
| Drop, sale, transfer, or script `RemoveItem` of a worn item for both hands | Both things come back |
| Bound weapon for both hands, such as the bow | Fills it. Both things come back when the effect ends |
| Bound weapon for one hand | The effect keeps its own list of what it replaced, and gives that back at its end |

Example: a player who casts Bound Bow has that spell back in its hand after the bow is gone.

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

A hotkey names no hand. An item that is not readied goes to its default hand. For a readied item:

| The item | What the hotkey does |
| --- | --- |
| Scroll in one hand | It is taken off |
| One-handed weapon in one hand, one copy | It is taken off |
| One-handed weapon in one hand, more copies | A second copy goes into the other hand |
| Scroll or one-handed weapon, one copy in each hand | Nothing |
| `BothHands` scroll, two-handed weapon, shield, torch | It is taken off |

A hotkey never takes off a spell, and it tries the left hand first:

| The spell | What the hotkey does |
| --- | --- |
| In no hand | It goes to the left hand, also when the left is filled and the right is empty |
| In the left hand only | It goes into the right hand too |
| In the right hand only | It goes into the left hand too |
| In both hands, or a readied `BothHands` spell | Nothing |

A hotkey for a shout that is already readied does nothing.

The favourites menu uses the same hands and tables as the inventory menu. Accept names no hand, and
each mouse button names its own.

A readied scroll shows the plain equip icon in the menus, in the left hand, the right hand, and both.
