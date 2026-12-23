---
type: Game Behaviour
title: Enchanting
description: How disenchanting teaches a base enchantment, how a new enchantment is scaled by skill, soul, and perks, how a weapon gets its charge, the magnitude slider, experience, and the check on a typed name.
tags: [game, magic, enchanting, soul-gems, inventory]
---

# Enchanting

At an arcane enchanter the player does two things. Disenchanting destroys an enchanted item and
teaches its base enchantment. Enchanting puts known base enchantments on a plain weapon or piece of
apparel and spends a filled soul gem. A made enchantment then acts like any other
[item enchantment](../magic/item-enchantments.md).

## Sources

- UESP "Skyrim:Enchanting" (<https://en.uesp.net/wiki/Skyrim:Enchanting>), for the menu rules and
  the perks.
- UESP "Skyrim:Enchanting Effects" (<https://en.uesp.net/wiki/Skyrim:Enchanting_Effects>), for
  every formula below.
- UESP "Skyrim:Leveling" (<https://en.uesp.net/wiki/Skyrim:Leveling>), for the skill experience.

- The install's perk records, for the entry points.

## Disenchanting

The item must be carried and enchanted. A staff, and an item with the `MagicDisallowEnchanting`
keyword, cannot be disenchanted. The player learns the last link of the enchantment's base chain
([enchantment records](../formats/enchantments.md)): `EnchWeaponFireDamage02` teaches its base, not
itself. "The magnitude is irrelevant for purposes of disenchanting", and "only one item per effect
may ever be disenchanted", so a known base is refused and the item stays.

## Which base fits which item

A weapon takes a fire-and-forget base with contact delivery. Apparel takes a constant-effect base.
A staff cannot be enchanted, and an item that already has an enchantment, from its record or from
a made one, cannot take another. A base's worn restriction list (`ENIT`) must name one of the
item's keywords: this is what keeps Fortify Archery off boots.

The item may take one base. `Mod # Applied Enchantments Allowed` (80) changes that: the Extra
Effect perk is a set-value entry of 2.

## Strength

UESP gives, for apparel, "rounded down":

```text
net magnitude = base magnitude * soul multiplier * skill multiplier * (1 + Enchanter perk)
                * (1 + specific perk modifier)
skill multiplier = 1 + (fEnchantingSkillFactor - 1) * (skill/100) * max(0.01, (skill - 14) / 85)
```

The soul multiplier is 1 for grand, 2/3 greater, 1/3 common, 1/6 lesser, and 1/12 petty. Every
perk term comes through `Mod Enchantment Power` (77), with the base bound to the enchantment tab
and the item to the item tab. In the install the Enchanter ranks are multiply-value entries of
1.2 to 2.0, each gated on not having the next rank. Fire Enchanter multiplies by 1.25 when the
enchantment tab has `MagicDamageFire`; an enchantment's `HasKeyword` reads the keywords of its
effects. So one product of perk factors covers the formula's perk terms.

The result is a power per base. A base's magnitude is multiplied by it where the `MGEF` has Power
Affects Magnitude, and its duration where it has Power Affects Duration. Both round down. UESP's
note that for Paralyze "only the duration is affected" is this flag rule. The install confirms the
flags: `EnchFortifyHealthConstantSelf` has `DATA` flags `0x00200A02`, which includes bit 21.

The skill is the Enchanting value as it is now. UESP: without the Unofficial Patch, Fortify
Enchanting "erroneously modifies Enchanting instead of Enchanting Power Modifier", so a potion
raises the skill term.

## Weapon charge

For a weapon "the maximum magnitude ... is generally not affected by the soul used". The soul
sets the charge instead: 250 petty up to 3000 grand ([soul trap](../magic/soul-trap.md)). One use
costs:

```text
charges per use = 3 * (base enchantment cost)^1.1 * (1 - sqrt(skill/200))
```

The costs of two bases add up before the power of 1.1. The skill term is capped below 200,
where a use would cost nothing. UESP says the charge per use is "calculated at the moment of the
usage", but the game stores the cost with the skill of the moment of making, as the next section
says.

## The magnitude slider in the game

The slider shows only for a weapon enchantment whose highest magnitude is above 1. Apparel never
gets one. It runs from 1 to the highest magnitude. Its step grows with that maximum:

| Highest magnitude | Step |
| --- | --- |
| 30 or less | 1 |
| Above 30 | 2 |
| Above 60 | 5 |
| Above 120 | 10 |

The highest magnitude is the strength above, rounded down. A base whose effect has Power Affects
Duration and not Power Affects Magnitude scales its duration instead. The chosen value is kept
within 1 and the maximum. When the maximum changes, the chosen value jumps to the new maximum.

The soul's share is its value over a grand soul's 3000. For apparel the magnitude is the maximum
times that share, at least 1. For a weapon the soul does not change the slider; it only gives the
charge. Before a gem is chosen, the menu previews with the largest soul among the listed gems. These
are all carried gems that hold a soul, whichever list is open. A highlighted gem does not count as
chosen. UESP says that a tiny soul lowers a weapon's maximum; the game has no such rule.

Charge and uses:

```text
total charge = soul value, through Mod Soul Gem Enchanting, at least 0
per use      = 3 x (sum of base cost x chosen / maximum)^1.1 x (1 - sqrt(skill / 200))
uses shown   = floor(total charge / per use)
```

The number of uses prints only while the slider is open.

The base cost is the `ENIT` cost under the manual cost flag, else the sum of the effect costs, then
Mod Spell Cost. The cost follows the chosen share of the maximum, so a perk that raises the maximum
does not raise the cost at the maximum. The new enchantment stores the per-use cost, fraction
dropped, with the manual cost flag set. The new item gets the total charge, fraction dropped.

The made item's gold value:

```text
apparel: item value + enchantment cost, rounded half up
weapon:  item value + 0.12 x charge + 8 x enchantment cost, fraction dropped
```

The item value is the record's value with [tempering](barter.md) and without any enchantment. The
enchantment cost is the stored per-use cost, for apparel too, so its fraction is dropped already.
Example: at Enchanting 15, apparel of 100 gold with a base cost of 11.33 and a grand soul is worth
`100 + 31 = 131`.

Example: a 25 gold sword, Fire Damage with base magnitude 10, Enchanting 15, no perks, a grand
soul. The base cost is `0.9 x 10^1.1 = 11.33`. The maximum is 10, so the slider runs 1 to 10 in
steps of 1.

- At 10: one use costs `3 x 11.33^1.1 x 0.7261 = 31.46`, so 95 uses. The sword is worth
  `25 + 0.12 x 3000 + 8 x 31 = 633`.
- At 5: one use costs `3 x 5.665^1.1 x 0.7261 = 14.68`, so 204 uses.

## Experience

UESP "Skyrim:Leveling" gives the base experience, which Enchanting's skill use multiplier then
scales:

| Action | Base experience |
| --- | --- |
| Enchant an item | 1 |
| Disenchant | `fDisenchantSkillUse` (0.0025) per gold of enchantment value: 1 per 400 gold |
| Recharge a weapon | The soul's charge times `fSkillUsageRechargeMult` (0.0002): 0.05 petty, 0.6 grand |

The enchantment value is the item's game value minus its record value: what the
[barter](barter.md) price adds for the enchantment.

## Typed names

The game checks a typed name only against a list of allowed characters. There is no word
filter on PC. The name takes at most 32 characters, the PC limit on [UESP](https://en.uesp.net/wiki/Skyrim:Enchanting).

The list is the rest of the `validNameChars` line in the interface font
configuration ([SWF text](../formats/swf-text.md#fontconfigtxt)). Every character of the name must
be in the list, matched exactly and with case. An empty name fails. A name that fails is dropped
with no message: the field closes and the item keeps the name it had, the made one or an earlier
typed one. A cancel keeps it too. The game uses the same check for the character name in the race
menu.

With the Japanese or Chinese language, the game also takes characters in fixed code-point
ranges:

| Language | Ranges, hexadecimal, both ends included |
| --- | --- |
| Japanese | 3040–309F, 30A0–30FF, 4E00–9FFF, 3400–4DBF |
| Chinese | 4E00–9FFF, 3400–4DBF, 20000–2A6DF, 2A700–2B73F, 2B740–2B81F, 2B820–2CEAF, 2CEB0–2EBEF, F900–FAFF, 2F800–2FA1F |

The language is the game's language setting, `Japanese` or `Chinese`, in any letter case. Other
languages get no extra range. One bad character refuses the whole name. Example: with the Japanese
setting, the hiragana character 3042 is allowed even when the font list lacks it.
