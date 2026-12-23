---
type: Subsystem
title: Crafting menu
description: How OpenSky drives craftingmenu.swf for a forge, a grindstone, an armour table, an alchemy lab, and an arcane enchanter.
tags: [engine, crafting, menu]
---

# Crafting menu

The rules behind the menu are on [the Skyrim page](../../skyrim/items/crafting.md).

## Crafting menu

Using a station opens `Interface\craftingmenu.swf` over the session. The engine calls
`/Menu.Initialize` and `SetPlatform`, writes the header into
`/Menu/MenuNameHolder/MenuName`, and sets `bCanCraft`. The header is
`<station name>: <sConstructibleMenuDescription>` at a forge,
`<sWeaponSmithing>: <sSmithingMenuDescription>` at a grindstone,
`<sArmorSmithing>: <sSmithingMenuDescription>` at an armor table, and
`<sAlchemy>: <sAlchemyMenuDescription>` at an alchemy lab. The lists are
`/Menu/InventoryLists/CategoriesListHolder/List_mc` and `.../ItemsListHolder/List_mc`, the
same list class as the [inventory menu](inventory-menu.md#list-data). At a forge OpenSky
shows the recipes the player can make now, all recipes, and then one tab per category that has
a recipe. An improve bench has one tab: `sArmor` ("ARMOR") at an armour table and `sWeapons`
("WEAPONS") at a grindstone. The alchemy lab's ingredient tab is `sIngredients` ("INGREDIENTS").

A recipe's category comes from the item it makes:

- Food goes under `sFood`.
- Otherwise the first of the item's keywords, in record order, that is in the table below
  names the tab.
- An item with keywords but no match goes under `sMisc`. An item with no keywords gets no tab.

The table holds material keywords, such as `WeapMaterialIron` or `ArmorMaterialIronBanded`, and
the generic craftable keywords, the default objects `GCK1` to `GCK8`. `HearthFires.esm` points
these at its `BYOHHouseCraftingCategory*` keywords. `ArmorMaterialScaled` goes under Steel and
`ArmorMaterialStormcloak` under Leather.

The tabs come in this fixed order: `sWood`, `sHide`, `sDraugr`, `sIron`, `sStudded`,
`sImperial`, `sSteel`, `sLeather`, `sDwarven`, `sElven`, `sFalmer`, `sOrcish`, `sEbony`,
`sGlass`, `sDragon`, `sDaedric`, `sJewelry`, `sFood`, `sGenericCraftKeywordName01` to `08`
(such as "HOUSE" and "WEAPON RACKS"), the four Dragonborn tabs, then `sMisc`. The Dragonborn
tabs, Bonemold, Chitin, Nordic, and Stalhrim, have no setting. Their titles are the
`$Crafting_$DLC2Armor*` keys of `interface\translate_english.txt`. `GCK9`, `GCKX`, and their
settings `sGenericCraftKeywordName09` and `10` make no tab.

The movie calls `CraftSelectedItem` or `CraftButtonPress` to make the selected recipe, and
`CloseMenu` to leave, which closes the session. At an alchemy lab the movie lists the carried
ingredients, with their known effects, on the ingredient tab and a Chosen tab. Activate chooses or
drops an ingredient, a chosen one shows as equipped, and R brews. The game shows the item in 3D
(`ShowItem3D`) and lets the player set an enchantment's charge; OpenSky answers those calls
and does nothing.

## Item card and skill bar

The movie's own text stays on screen until the engine replaces it: "Select items to craft" at
the top, "Additional Description" under the card, and example values in the bottom bar. The
names below were read from `interface\craftingmenu.swf`.

- The top line, `/Menu/MenuDescriptionHolder/MenuDescription`, gets the station's description:
  `sConstructibleMenuDescription` at a forge, `sSmithingMenuDescription` at a grindstone or an
  armour table, `sAlchemyMenuDescription` at a lab, and `sEnchantMenuDescription` at an
  enchanter.
- The card is `/Menu/ItemInfoHolder/ItemInfo`. Its `itemInfo` setter takes the same object as
  the [inventory's item card](inventory-menu.md#item-card). The menu's `FadeInfoCard(true)`
  then fades the card in, and `FadeInfoCard(false)` fades it out.
- `FadeInfoCard(true)` also shows the line under the card,
  `.../AdditionalDescriptionHolder/AdditionalDescription`. `FadeInfoCard(false)` hides it only
  when the menu's `bHideAdditionalDescription` is set. OpenSky sets it at the recipe stations and
  clears it at the enchanter and the lab, so there the line stays.
- The bottom bar's `UpdateCraftingInfo(skill, level, percent)` turns the player card into the
  skill bar: the skill's name, its level, and the progress to the next level in percent.

The rules for the card and the line are on the Skyrim page:
[the enchanter's card](../../skyrim/items/crafting.md#the-enchanters-card),
[the lab's card](../../skyrim/items/crafting.md#the-alchemy-labs-card), and
[the line](../../skyrim/items/crafting.md#the-line-under-the-card). At a forge, a grindstone, or an
armour table the card shows the item the recipe makes. The line is HTML text, one `<font>` colour
for each entry.

The skill bar shows the skill the bench trains (`WBDT`).

The card has its own enchanting type, `ICT_CRAFT_ENCHANTING` (15) in the movie's
`InventoryDefines`. OpenSky sends it in every list of the enchanter but Disenchant, with
`totalCharges` (the uses) and `usedCharge` (the percentage left after one use). With `sliderShown`
set, the card goes to its `Craft_Enchanting` frame and shows `totalCharges` beside "Charges". While
the slider is open the arrow keys move it instead of changing the tab. Without `sliderShown`, the
same type shows a weapon (`damage`), apparel (`armor` and `skillText`), a soul gem (`soulLVL`), or an
enchantment. A slider value that costs too much goes back through the movie's own slider call.

## Buttons and questions

The movie keeps its four bottom-bar labels in `/Menu.ButtonText`: select, exit, aux, and craft.
Setting `bCanCraft` runs the movie's `UpdateButtonText`, which hides the craft label while
`bCanCraft` is false. An empty label hides its button. Observed per station:

| Station | Select | Aux | Craft shown |
| --- | --- | --- | --- |
| Forge | `sCreate` | none | never |
| Grindstone, armor table | `sSelect` | none | while a row is highlighted |
| Alchemy lab | `sRemove` on a chosen ingredient, else `sAdd` | `sClearSelections` once one is chosen | with two chosen ingredients |
| Arcane enchanter | `sLearn` on a disenchant row, else `sSelect` | `sRenameItem` with a full choice, not on Disenchant | not on Disenchant |

Exit is `sExit` everywhere. Each question box has `sYes` and `sNo`:

- A forge recipe the player can make asks `sConstructibleMenuConfirm` first. A grindstone or
  armor table asks `sSmithingConfirm`. A recipe the player cannot make shows its refusal (see
  [Refused crafts](../../skyrim/items/crafting.md#refused-crafts)) as a HUD notice.
- Leaving an alchemy lab always asks `sQuitAlchemy`. Leaving an arcane enchanter asks
  `sQuitEnchanting` once an item, enchantment, or soul gem is chosen.
- The aux key (Y) clears the chosen ingredients at a lab. At an enchanter it opens the
  [text entry box](text-entry.md) under `sEnterItemName`; the name goes on the item
  made.

The lab's "two chosen ingredients" stands in for the game's "the chosen ingredients make a
potion".
