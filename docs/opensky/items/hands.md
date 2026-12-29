---
type: Subsystem
title: Hands
description: How OpenSky picks the hand of an item or a spell, and gives back what a two-handed thing replaced.
tags: [inventory, equipment, magic, ui]
---

# Hands

The game's rules are on [the Skyrim page](../../skyrim/items/hands.md).

## From a press to a hand

Every menu, the hotkeys, and `openskycli game` pass on how the player asked: Activate, the right or
the left attack button, or a hotkey. `HandUseRule` turns that press, the hands that hold the thing
now, and the number of copies into one action. The menus never pick a hand themselves, so a new menu
gets the same tables.

A menu that is open reads the mouse buttons through the player's bindings. When the player swaps the
attack buttons, the menus follow.

## Two owners of one pair of hands

The equipment runtime holds weapons, shields, and torches. The spellbook runtime holds spells, and
also scrolls, because a hand casts a scroll like a spell. Neither knows the other's rules. So the
hand memory sits above both, in the magic feature, which already reads both.

`HandMemoryState` keeps the hands as they were at the last check. `settle` compares them with the
hands now, and that difference alone says whether something for both hands came or went. So a new way
to change the hands, such as a script native, needs no call of its own: the check at the start of
each frame finds it.

The memory is saved in the `HNDM` chunk ([save format](../formats/save.md)). The hands of the last
check are not saved, so the first check after a load only looks.
