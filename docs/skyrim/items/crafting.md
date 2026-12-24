---
type: Game Behaviour
title: Crafting
description: Which recipes a crafting station offers, how a recipe is checked, what a craft gives, how tempering raises quality, and the messages for a refused craft.
tags: [game, crafting, inventory, conditions]
---

# Crafting

A crafting station is a `FURN` base with workbench data (`WBDT`). Using it opens a crafting
session. The record layouts are on [recipes](../formats/recipes.md) and
[world records](../formats/world-records.md).

## Which recipes a station offers

A recipe's `BNAM` names a keyword. A station offers every recipe whose keyword is in the
station's `KWDA`. The bench type does not decide this. A station whose keywords name no recipe,
opens a session with no recipes. An alchemy lab (bench type alchemy or alchemy experiment)
brews from ingredients instead ([alchemy](alchemy.md)). Enchanting uses its own system,
not `COBJ`.

## The verdict

The conditions decide whether the recipe is listed at all. The CK wiki calls them "Match
Conditions", the "pre-requisites for the recipe to appear in the crafting menu" ([Constructible
Object](https://ck.uesp.net/wiki/Constructible_Object)). So the crafting menu hides a recipe whose
conditions fail. Missing components only mark the row as not makeable.

## What a craft writes

After the write, one skill use is reported for the station's `WBDT` skill:

```text
use = 25 + 3 x (value x number made) ^ 0.65
```

The number made is inside the power. `value` is the base value of one made item. When value x number
is 0 or less, 1 is used in its place. The three numbers are the settings `fConstructibleSkillUseConst`,
`fConstructibleSkillUseMult`, and `fConstructibleSkilluseExp`. UESP "Skyrim:Leveling" writes the
count outside the power, which is not what the game does. The `AVIF` skill-use multiplier and offset
then turn the amount into experience ([skill advancement](../progression/skill-advancement.md)). A
bench with no skill reports nothing.

Example: 24 items of value 1 give `25 + 3 x 24^0.65 = 48.7`.

## Which copies are used up

A recipe asks for an item and a number, and names no copy. This holds for every station, such as the
forge, the smelter, and the tanning rack, for the parts of a temper, and for an
[alchemy](alchemy.md) brew.

1. Plain copies go first. A plain copy has no extra data, so it is not stolen and has no owner.
2. Copies with extra data, such as a stolen mark, go only when the plain ones are used up. Among
   them, the first stack in the item's list goes first.
3. A copy the player wears is skipped when enough other copies are left.

The made item is clean and has no owner, also when stolen parts were used.

The arcane enchanter is different: it removes the copy that the player chose.

Example: the player has 3 clean and 2 stolen iron ingots. A recipe with 4 ingots uses the 3 clean
ones and 1 stolen one.

## Tempering

A sharpening wheel or an armor table (bench types smithing weapon and smithing armor) improves
an item instead of making one. Its recipes look like crafting recipes, but the created object
is the item to improve. Checked on the install: `TemperArmorIronCuirass` creates the iron
cuirass from one iron ingot, with the conditions `EPTemperingItemIsEnchanted != 1` OR
`HasPerk == 1` (Arcane Blacksmith).

A temper uses up the parts and keeps the item count. `EPTemperingItemIsEnchanted` reads whether that
item's record has an enchantment.

The best quality a smith reaches is worked out like this (UESP "Skyrim:Smithing" approximates it
with an effective skill):

1. Start with `1.1 + 0.005 x (1 + 0.5825 x (Smithing - 15))`. The result is at least 1.
2. When it is above 1.1, the part above 1.1 goes through the Mod Tempering Health perk entry
   point. That part cannot go below 0.
3. Round to the nearest 0.1.

The shown bonus is `(quality - 1.1) / 0.5 x 9 + 1`, at least 0. Body armour gets twice that. A
temper is possible only when the shown bonus grows by at least 1.

Qualities 1.1 to 1.6 are Fine, Superior, Exquisite, Flawless, Epic, and Legendary. The names come
from the string settings `sHealthDataPrefixWeap1` to `6` for weapons and `sHealthDataPrefixArmo1`
to `6` for armour. A level past the sixth reads as the sixth name with the extra levels, such as
`Legendary +1`.

Example: Smithing 100 with no perk gives `1.1 + 0.005 x 50.51 = 1.353`, which rounds to 1.4,
Flawless. The shown bonus is 6.4 on a weapon and 12.8 on body armour.

### Temper skill use

```text
use = (new quality - old quality) x fTemperingSkillUseMult
      x (value ^ fTemperingSkillUseItemValExp x fTemperingSkillUseItemValMult
         + fTemperingSkillUseItemValConst)
```

`Update.esm` gives 1, 0.6, 8, and 25 for the four settings, in that order. Quality is the item's
condition number: 1.0 plain, 1.1 Fine, up to 1.6 Legendary. The value is the record's own value, at
least 1. The enchantment and the old temper are not counted. The old quality is the quality of the
copy that is improved.

Example: one step (0.1) on an item of value 100 gives `0.1 x (100^0.6 x 8 + 25) = 15.18`.

## The enchanter's card

The game tries these rules in order:

1. An item is chosen, at least one enchantment is chosen, and the item list or the enchantment list
   is open: the card shows the finished item with its new enchantment. The same happens in every
   list but Disenchant when item, enchantment, and gem are all chosen. The name is the item's own
   name with any temper suffix, never the enchantment, and the value is the made item's
   [new gold value](enchanting.md#the-magnitude-slider-in-the-game).
2. The enchantment list is open and the highlighted row is already chosen: a magic card of the new
   enchantment, with its real strength.
3. Any other enchantment row: a magic card of the base enchantment, with name, effect text, cost,
   cast time, school, and level.
4. An item row: the normal item card.

In the Disenchant list the card is the normal one. In every other list it is the special
enchanting card, type 15. It also gets the number of uses and the charge percentage left after one
use:

```text
uses       = floor(full charge / cost of one use)     (0 when the cost is 0)
percentage = (charge - cost) x 100 / charge           (0 when the charge is 0)
```

Example: a charge of 3000 and a cost of 31 give 96 uses and 98.97 percent.

The two numbers follow the chosen parts, never the highlighted row:

- No enchantment is chosen, or the first chosen one is for apparel: both are 0.
- A weapon enchantment is chosen: both are real on every row, even with no item and no gem chosen.
  The cost is that of all chosen enchantments at their chosen strength. The charge is that of the
  chosen gem, or of the [largest listed soul](enchanting.md#the-magnitude-slider-in-the-game).

Example: with nothing chosen, a highlighted grand soul gem gives 0 and 0, not 3000.

The movie picks the first layout that fits:

| The card has | Layout |
| --- | --- |
| The slider mark | The slider, with the number of uses |
| A damage value | Weapon, with the damage |
| An armour value | Armour, with the rating and the skill text |
| A soul level | Soul gem, with the name of the soul |
| None of these | Enchantment |

Only the slider layout prints the uses. The percentage only sets the charge meter, and the meter is
invisible when both numbers are 0. The effect text shows when the card has one.

A mark tells the card to show the [magnitude slider](enchanting.md#the-magnitude-slider-in-the-game)
while the slider is open. The slider shows only for a weapon enchantment with a maximum above 1.
Each change builds the preview again, so the effect text, uses, and charge follow the chosen
strength. When one use then costs more than the full charge, `sEnchantInsufficientCharge` shows,
the sound descriptor `UIActivateFail` (`0006D1C6`) plays, and the slider goes back to its last
value. The same sound plays for the other refused actions at the enchanter, and for a refused craft.

The same check runs when a weapon enchantment or a gem is chosen. There the game first sets every
chosen strength to 1 and tries again. Only when one use still costs more than the charge does the
message show and the sound play, and the row is not chosen.

## The alchemy lab's card

Until the chosen ingredients make a potion, the card shows the highlighted ingredient. Once they
make a potion, the card shows that potion, whatever row is highlighted.

## The line under the card

The line is `sRequirementsText` ("Requires"), a colon, a space, and then the entries, joined by a
comma and a space. An entry prints these parts:

1. The needed count and a space, only when it is above 1.
2. The name.
3. A space and the owned count in round brackets, only at the forge and temper stations and only
   when the player owns at least 1.

An entry with fewer owned than needed is grey, `#777777`. The others are white, `#FFFFFF`. The
colour covers the whole entry and the comma after it. Example at a forge, with 2 ingots and 7
strips owned: `Requires: 5 Iron Ingot (2), 3 Leather Strips (7)`, the first grey and the second
white.

| Station | Entries |
| --- | --- |
| Enchanter | `sItem`, one `sEnchantment` for each allowed enchantment, `sSoulGem` |
| Alchemy lab | `sIngredient`, `sIngredient`, `sOptional` |
| Forge, workbench, grindstone, and others | The real parts, with the needed and owned counts |

At the enchanter and the lab each entry needs 1, and has 0 or 1. These numbers never print there;
they only choose the colour. The name of the chosen thing replaces the general word. The empty
optional place at the lab is grey too. The chosen ingredients fill the places in the order of
choosing, and when one is taken out, the later ones move up. With the Extra Effect perk there are
two enchantment entries.
Example: at the enchanter with only an Iron Sword chosen, the line is
`Requires: Iron Sword, Enchantment, Soul Gem`, with the first name white and the other two grey.

At the forge and temper stations the line hides while the card fades out. At the enchanter and the
lab it stays.

## Refused crafts

A craft that fails shows a string setting on the HUD:

| case | setting |
| --- | --- |
| a forge recipe without its components | `sLackRequiredToCreate` |
| a temper whose `EPTemperingItemIsEnchanted` condition fails | `sLackRequiredPerkToImproveMagical` |
| a temper whose other condition fails, such as a material perk | `sLackRequiredPerksToImprove` |
| a temper without its components | `sLackRequiredToImprove` |
| a copy whose shown bonus would not grow by at least 1 | `sLackRequiredSkillToImprove` |
