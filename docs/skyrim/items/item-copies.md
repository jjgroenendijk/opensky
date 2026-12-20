---
type: Game Behaviour
title: Item copies
description: How the game keeps a custom name and a poison on one copy of an item.
tags: [engine, inventory, crafting, enchanting, soul-gems]
---

# Item copies

The game keeps facts that belong to one copy of an item, not to the record, in an extra data list on
each copy.

## Names and poisons

The game keeps two more facts on each copy:

- **A custom name.** The name typed at the enchanter is checked by a word filter first; a name
  that fails is not used. An accepted name goes on the new copy, not on the base record. The
  inventory and favourites menus show one row per copy whose own facts differ, such as a name, an
  enchantment, a charge, a poison, or a temper level. That row shows the custom name, and the
  other rows show the base name. The name stays with the copy when it is dropped, worn, or sold.
- **A poison.** The poison and its doses left belong to the weapon copy it was put on, not to the
  base weapon. Taking the weapon off keeps the poison on that copy.
