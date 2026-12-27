---
type: Game Behaviour
title: Item menu bottom bar
description: The bar under the inventory, container, barter, gift, and magic menus - the player numbers the game sends,
  the page each kind of item shows, the bracketed difference, and when the game sends them again.
tags: [engine, ui, menu, swf, inventory, scaleform]
---

# Item menu bottom bar

The bar under an item menu shows the player's own numbers beside the selected item, such as the
armour rating, the weight carried, and the gold. The game sends the numbers in one object, and the
movie writes every text and meter itself.

## The call

The game calls `UpdatePlayerInfo` on the menu:

| Menu | Arguments |
| --- | --- |
| Inventory, container, magic, crafting | The info object |
| Barter | Player gold, merchant gold, merchant name, the info object |
| Gift | One number, the favour points |

The object has the same fields in every menu:

| Field | Value |
| --- | --- |
| `damage` | See [Damage](#damage) |
| `armor` | The player's armour rating with worn pieces, spells, and potions; not rounded, with no cap |
| `warmth` | Only while [Survival Mode](item-card.md#warmth) is on: the sum of the warmth of the worn items, plus actor value 76 |
| `encumbrance` | The weight carried, rounded, a half up |
| `maxEncumbrance` | The carry weight after its perk entry point, rounded the same way |
| `gold` | The number of gold coins |
| `health`, `magicka`, `stamina` | The current values, not rounded |
| `maxHealth`, `maxMagicka`, `maxStamina` | The full values; temporary fortify effects count |
| `healthColor`, `magickaColor`, `staminaColor` | `#189515` when the full value is more than 0.001 above the base value, `#FF0000` when it is more than 0.001 below, else `#FFFFFF` |
| `shoutPoints`, `maxShoutPoints` | The current and the permanent voice points |
| `dragonSoulText` | "1 Dragon Soul" for one, else "n Dragon Souls" |

The level is not among them. It belongs to the journal's own bar.

## Damage

`damage` is the damage of the right-hand weapon, plus the arrows or bolts, plus the left-hand weapon.
Each part is rounded, a half up, before the sum. The ammunition counts only with a bow or a crossbow
in the right hand. A spell, a torch, a shield, and an empty hand give 0.

One weapon is worked out in this order:

1. the base damage times the global weapon damage multiplier;
2. plus the tempering;
3. times the skill factor, `1 + skill / 200`, with the skill held to 0 to 100;
4. plus the melee damage actor value; a hand-to-hand weapon adds the unarmed damage instead, and a
   bow, a crossbow, or a staff adds nothing;
5. the perk entry points Mod Attack Damage, then Calculate Weapon Damage. The first holds the
   [fortify effects](../combat/melee-damage.md#fortify-effects);
6. times the attack damage multiplier actor value.

## The page

The movie picks a page by the kind of the selected item:

| Selected item | Page | Texts |
| --- | --- | --- |
| Armour | `Armor` | Armour rating, warmth, carry weight, gold |
| Weapon or ammunition | `Weapon` | Damage, carry weight, gold |
| Potion or food with `potionType` 0, 1, or 2 | `HealthPotion`, `MagickaPotion`, `StaminaPotion` | That meter, carry weight, gold |
| Any other potion or food, a book, an ingredient, a key, a misc item, or nothing | `Default` | Carry weight, gold |
| Spell | `MagicSkill` | The name of the school, its level, and a meter, from the item card's `magicSchoolName`, `magicSchoolLevel`, and `magicSchoolPct` |
| Power or active effect | `Magic` | No carry weight or gold |
| Shout | `Shout` | `dragonSoulText` |

- The armour rating, the warmth, and the damage are rounded down.
- Carry weight is `encumbrance` rounded up, "/", and `maxEncumbrance` rounded down.
- The meters show "current/max", both rounded down.
- The warmth label and number show only when the object has a `warmth` field.

The barter menu has its own pages: `Barter`, `Barter_Armor`, and `Barter_Weapon`. They show both
purses, and the damage, or the armour rating and warmth. They never show the carry weight.

## The difference in brackets

The game works out the difference, and the item card carries it as `armorChange`, `damageChange`, or
`warmthChange`. The movie rounds it and writes it after the player's number: " (+n)" in `#189515`
above 0, " (-n)" in `#FF0000` below 0, and nothing for 0 or a missing field.

For armour, clothing, and shields, the difference is the item's rounded rating less the rounded
rating of each worn piece that shares a body slot with it. A worn piece counts once, however many
slots it shares. The worn piece itself gives 0. A row on the container's side never counts as worn.

For a weapon, the difference is its rounded damage less that of the right-hand weapon and less that
of the left-hand weapon. One-handed and two-handed weapons use the same rule. Example: with two worn
swords of 10, a sword of 12 shows (-8), and one of the worn swords shows (-10).

The equipped ammunition changes the result only when a weapon is in the right hand:

| Right hand | Item | Effect |
| --- | --- | --- |
| Bow or crossbow | A weapon of another kind | The ammunition's damage is taken off too |
| A weapon of another kind | Bow or crossbow | The ammunition's damage is added |
| Bow or crossbow | The same kind | None |

For ammunition, the difference is its damage less that of the equipped ammunition. Only an arrow with
a bow in the right hand and a bolt with a crossbow have one.

The game keeps the damage of the worn weapons and ammunition from the moment they were equipped. A
later change of the skill, a perk, or the tempering does not count until they are equipped again.

## When it is sent

- When a menu opens: the categories, the item list, then `UpdatePlayerInfo`.
- After an item is equipped, used, dropped, taken, stored, sold, or given, and after a script adds or
  removes one: the list, the item card, then `UpdatePlayerInfo`. One action that moves several
  items sends it once.
- When only the selection moves, the game sends nothing. The movie asks for the new item card and
  picks the page from the numbers it has.
- When the item panel closes, the bar goes to `Default`, or to `Magic` in the magic menu.

In the barter menu only the gold is drawn at once. The damage, the armour rating, and the warmth are
drawn with the next item card. So after the sale of a worn piece, the old rating stays until the
selection changes.
