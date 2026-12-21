---
type: Subsystem
title: Enchanting
description: How OpenSky reads the form lists for an enchantment, where a made enchantment is kept, and how the enchanting menu runs.
tags: [engine, magic, enchanting, soul-gems, inventory]
---

# Enchanting

The game's rules are on [the Skyrim page](../../skyrim/items/enchanting.md).

The list of worn restrictions (`ENIT`) is read through the app, which owns the form lists and the
keyword index.

OpenSky follows the unpatched game for the skill. OpenSky follows the game for the charge per use.

## Where a made enchantment lives

No plugin holds a made enchantment, so the player's enchanting component does: the known bases and
every made enchantment, with its bases, a power per base, its charge, and its cost per use at
Enchanting 0. A made
enchantment takes a FormID in mod index `0xFF` from `0xFF600000` up, below the brewed potions. The
enchanted [item copy](item-copies.md) names it. Its effects are rebuilt from the base
records whenever they are needed, so they stay right if a base record changes in a mod update.
Each base keeps its effects in the plugin that holds it, so one made enchantment can combine
bases from different plugins.

The equipped role goes to an item's best copy, and a made enchantment ranks above a plain copy of
the same temper. So an enchanted copy is the one an equip wears. The save keeps the component in
the `ENCK` chunk ([save chunks](../formats/save-actor-chunks.md)).

## Enchanting menu

Using an arcane enchanter (a `FURN` whose `WBDT` bench type is enchanting) opens the
[crafting menu](../ui/crafting-menu.md#crafting-menu) with the header
`<sEnchanting>: <sEnchantMenuDescription>`. It has four tabs in this order:

| Tab | Setting | Rows |
| --- | --- | --- |
| Disenchant | `sDisenchant` | Carried enchanted items, known enchantments included; no staff |
| Item | `sItem` | Carried plain weapons and apparel |
| Enchantment | `sEnchantment` | The known base enchantments |
| Soul Gem | `sSoulGem` | Carried filled soul gems, with the soul's size |

The accept key on a Disenchant row asks `sConfirmDisenchant` with Yes and No. Yes destroys
the item. A new enchantment shows `sEnchantmentsLearned` in a message box with one Ok button
(`sOk`); `%s` is the enchantment's name. A known one shows `sEnchantmentKnown` on the HUD and
keeps the item. On the other tabs the accept key chooses the row, or takes it out again. The
second key makes the item. Without an item, an enchantment, and a gem it shows
`sEnchantMustChooseItems`. A base that does not fit the item shows `sEnchantArmorIncompatible`,
and an empty gem `sEnchantInsufficientCharge`. Otherwise it asks `sEnchantItem` and makes the
item on Yes.

Choosing a weapon base with a weapon chosen opens the movie's magnitude slider when the
slider applies: OpenSky calls `ShowSlider(maximum, 1, value, step)` on the menu. The movie calls
`CalculateCharge([value])` as the slider moves, and `SliderClose([accepted])` when it
closes. The kept value is the last one `CalculateCharge` sent; a cancel keeps the value from
before. While the slider is open, the arrow, accept, and cancel keys go to the slider. The
readout shows the magnitude and the uses.

With a full choice, the third key opens the [name field](../ui/text-entry.md) titled by the
`sEnterItemName` button text. The name takes at most 32 characters, the PC limit on
[UESP](https://en.uesp.net/wiki/Skyrim:Enchanting). In Japanese and Chinese the check also accepts
that language's characters; the app passes the language to the movie loader. Without a name, the
made enchantment is named after its bases, joined by ` + `. A typed name goes on the made
[copy](item-copies.md), and the enchantment keeps the names of its bases.

## Commands

- `openskycli record` reads the install's perk records.
