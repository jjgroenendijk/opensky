---
type: Game Behaviour
title: Item card
description: The item card beside the inventory, container, and crafting lists - the fields the game sends to
  the movie, the scroll and warmth numbers, and how the card recharges a weapon.
tags: [engine, ui, menu, swf, inventory, scaleform]
---

# Item card

The item card describes the selected row: its name and kind, value and weight, damage or
armour rating, its effects, and whether it is a favourite or stolen. An ingredient's unknown effect
shows as `?`. The damage and rating are the player's own, after the weapon's or armour type's
skill and the perks ([UESP Weapons](https://en.uesp.net/wiki/Skyrim:Weapons#overview),
[UESP Armor](https://en.uesp.net/wiki/Skyrim:Armor)):

- Damage: `round((WEAP DATA damage + tempering) × (1 + skill / 200) × Mod Attack Damage perks)`, with
  the smaller terms of [the bottom bar's damage](item-menu-bar.md#damage).
- Armour: the [armour rating](../items/inventory-equipment.md#armour-rating) of the piece, with the
  piece's perks, such as Agile Defender. The bar below the menu shows
  [the player's whole rating](item-menu-bar.md#the-call).

The movie shows the same card. On a change of row, the menu calls `RequestItemCardInfo` through
`GameDelegate`. The game answers through the `UpdateItemCardInfo` callback the menu registers,
with one object that becomes `ItemCard_mc.itemInfo`. These fields and numbers were read from the
installed `itemcard.swf` and its `InventoryDefines`:

| Field | Meaning |
| --- | --- |
| `type` | the card page: `ICT_ARMOR` 1, `ICT_WEAPON` 2, `ICT_MISC` 3, `ICT_BOOK` 4, `ICT_FOOD` 5, `ICT_POTION` 6, `ICT_INGREDIENT` 8, `ICT_KEY` 9, `ICT_SOUL_GEMS` 12 |
| `name`, `value`, `weight` | the header line. The weight is that of one piece before perks, and 0 for an [item with no weight](../items/inventory-equipment.md#items-with-no-weight) |
| `damage`, `armor` | the weapon and armour numbers |
| `damageChange`, `armorChange`, `warmthChange` | [the difference](item-menu-bar.md#the-difference-in-brackets) from what the player wears |
| `count`, `stolen`, `favorite` | the stack size and the marks |
| `poisoned`, `usedCharge` | on weapons: a poison is on it, and the charge left after one more use, in percent |
| `soulLVL` | the soul in a soul gem |
| `potionType` | on potions and food: 0 Health, 1 Magicka, 2 anything else, as for [scrolls](#scrolls) |
| `pickpocketChance` | only while pickpocketing: 0 to 100, [for one piece](../crime/pickpocket.md#the-chance) |
| `skillText` | on armour: the name of the skill record of its weight class, `AVLightArmor` ("Light Armor") or `AVHeavyArmor` ("Heavy Armor"); empty for clothing |
| `effects` | the effect text of a potion, food, weapon, or armour piece; a weapon's or armour's non-empty `DESC` comes first |
| `itemEffect0` to `itemEffect3`, `numItemEffects` | an ingredient's known effects; the movie shows `$UNKNOWN` for an index below `numItemEffects` that has no name |
| `charge` | a weapon's charge left, in percent; the Charge button reads it |
| `description` | a book's `CNAM` line. When it is not empty, the movie goes to its `Books_Description` frame and shows it in `BookDescriptionLabel` |

## Scrolls

A scroll uses the potion page, card type 6. There is no separate scroll page.

- `name`, `count`, `weight`, `stolen`, and `value` are as on other cards.
- `spellCost` is the gold value again, not a Magicka cost.
- `potionType` comes from the actor value of the main effect: 0 for Health, its regeneration, and
  its rate; 1 for the same three of Magicka; 2 for everything else.
- `effects` is the record's own description if it has one, else the text of its effects.
- The game sends no skill name, so the skill text stays empty.

## Warmth

The armour card shows a warmth number only while the global `Survival_ModeToggle` of
`ccQDRSSE001-SurvivalMode.esl` is exactly 1. Every `ARMO` gets it then, clothing and shields
included. At any other time the `warmth` and `warmthChange` fields are missing, and the movie uses
its normal layouts. A torch's card has no warmth field.

The number is a sum over the body part keywords of the item: `ArmorCuirass` or `ClothingBody`,
`ArmorHelmet` or `ClothingHead`, `ArmorGauntlets` or `ClothingHands`, and `ArmorBoots` or
`ClothingFeet`. An item with the keyword `Survival_ArmorWarm` uses the warm set, one with
`Survival_ArmorCold` the cold set, and any other item the normal set:

| Set | Body | Head | Hands | Feet |
| --- | --- | --- | --- | --- |
| Normal | 27 | 18 | 13 | 13 |
| Warm | 54 | 29 | 24 | 24 |
| Cold | 17 | 8 | 7 | 7 |

The sum is rounded to the nearest whole number, a half up. Jewellery and items without one of the
keywords give 0. Example: a pair of plain boots gives 13, and a pair with `Survival_ArmorWarm`
gives 24.

`warmthChange` is the item's warmth less the warmth of the worn armour that it would replace. A worn
piece that shares a body slot with the item counts, once, however many slots it covers. The result
can be negative, and it is 0 for the piece the player wears. Example: a cold hood worth 8 replaces a
normal one worth 18, so the change is −10.

## Recharging

The movie's Charge button calls `AttemptChargeItem`. When the card's `charge` is below 100 it
calls `GameDelegate` `ShowSoulGemList`.
