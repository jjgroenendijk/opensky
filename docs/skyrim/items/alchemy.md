---
type: Game Behaviour
title: Alchemy
description: "How the game makes a potion or a poison from two or three ingredients: shared effects, strength, value, the made item, learning effects, and poison on a weapon."
tags: [engine, alchemy, crafting, inventory, perks]
---

# Alchemy

An alchemy lab is a crafting station whose workbench data (`WBDT`) has the alchemy bench type.
It offers no `COBJ` recipes ([crafting](crafting.md)). Instead the player chooses two or
three carried ingredients, and the lab makes a potion or a poison from the effects they share.
Its menu uses the movie `Interface\craftingmenu.swf`, which all crafting stations share.
Sources: UESP [Skyrim:Alchemy](https://en.uesp.net/wiki/Skyrim:Alchemy) and
[Skyrim:Alchemy Effects](https://en.uesp.net/wiki/Skyrim:Alchemy_Effects) for the formulas, and
the CK wiki [Perk Entry Point](https://ck.uesp.net/wiki/Perk_Entry_Point) and
[Ingredient Script](https://ck.uesp.net/wiki/Ingredient_Script) for the perks and natives. The
formulas come from community measurements, not from a spec.

## Shared effects

An `INGR` record lists four effects. An effect is shared when at least two chosen ingredients
list the same `MGEF`. Each ingredient can give its own magnitude and duration for that effect.
The brew uses the version whose cost at power 1 is highest.

A brew with no shared effect fails. The ingredients are still used up, as in the game, and the
player gets `fWortFailSkillUseMagnitude`, 5 in `Skyrim.esm`, as skill use. The notice is
`sPotionCreationFailed`.

## Strength

The power factor is:

```text
power = fAlchemyIngredientInitMult * (1 + (fAlchemySkillFactor - 1) * skill / 100)
```

Skyrim.esm sets `fAlchemySkillFactor` to 1.5. `fAlchemyIngredientInitMult` is not in the
plugin, so its engine default 4 from UESP applies. Power scales the magnitude only when the
`MGEF` has "Power Affects Magnitude", and the duration only when it has "Power Affects
Duration". Both round to the nearest whole number.

Mod Alchemy Effectiveness (entry point 66) multiplies power for each effect. The Alchemist,
Physician, Benefactor, and Poisoner perks use it, and so does Fortify Alchemy, through the
`AlchemySkillBoosts` and `PerkSkillBoosts` perks. While the entry point runs, the EPAlchemy
conditions read the brew in progress: `EPAlchemyGetMakingPoison` reads whether it is a poison, and
`EPAlchemyEffectHasKeyword` reads the keywords of the effect being scaled ([world
conditions](../scripting/condition-functions-world.md#spells)).

## Potion or poison

The costliest effect decides. If it has the Hostile flag, the brew is a poison; otherwise it is
a potion. Purify Alchemy Ingredients (entry point 73, the Purity perk) keeps only the effects
that match: good ones in a potion, bad ones in a poison.

## Value

The cost of one effect is:

```text
cost = floor(BaseCost * (magnitude * duration / 10) ^ 1.1)
```

A magnitude of 0 counts as 1, and a duration of 0 counts as 10 seconds. The value of the brew is
the sum of its effect costs. An effect with the hidden flag does not add to the value.

The skill use of a successful brew is the value of the made item, after perks.

## The made item

The name is `sCreatedPotionNamePrefix` or `sCreatedPoisonNamePrefix`, then the name of the costliest
effect, for example "Potion of Restore Health". Two brews with the same effects make the same item,
so they stack.

Everything else is a copy of a template record: the model, the sounds, the keywords, and the weight.
The [default objects](../formats/records.md#dobj) name the two templates. Only potion or
poison decides which one is used, not the effect or its strength.

| Brew | Default object | Template | Model | Weight |
| --- | --- | --- | --- | --- |
| Potion | `BAPO` | `DefaultPotion` | `Clutter\Potions\PotionHealthLesser.nif` | 0.5 |
| Poison | `BAPS` | `DefaultPoison` | `Clutter\Potions\PoisonDamageStamina01.nif` | 0.5 |

The lab shows the same model before the brew
([item preview](../ui/item-preview.md#which-model)).

Mod Potions Created (entry point 89) sets how many items one brew makes, with the made item
bound as the item. The number is rounded to the nearest whole number, with halves up, and is never
below 0. Example: 2.5 gives 3 items.

The brew's notice is `<sCreated> <name>`, or `<sCreated> (<count>) <name>` for more than one.
When the brew taught effects, a line `<sDiscoveredEffects>:` and one line per new effect follow.

## The order of a brew

A successful brew does these steps in this order:

1. The potion is added.
2. The skill use is given.
3. The notice shows, and the count of potions mixed goes up.
4. The ingredients are removed.
5. The effects are learnt.

A brew removes one item of each chosen ingredient. It takes plain copies before stolen ones, by the
same rule as [every other recipe](crafting.md#which-copies-are-used-up).

## Learning effects

The player knows an effect of an ingredient once it is learnt. Brewing teaches every shared effect
of every chosen ingredient. A failed brew shares no effect, so it teaches nothing. Eating an
ingredient teaches its first effect. Mod Initial Ingredient Effects Learned (entry point 72, the
Experimenter perk) sets how many first effects eating teaches.
Each effect eating teaches shows a HUD notice, `sDiscoveredIngredientEffectEating` with the
effect's name and the ingredient's name in its two `%s`.

The game also has a rule that teaches effects by use. Each brew adds `iIngredientAlchemyUses` uses
to an ingredient, and at `iIngredientUseEffectThreshold` (25) uses the next unknown effect is
learnt. `Skyrim.esm` sets the first to 0, so this never happens in the normal game.

The Papyrus natives `Ingredient.LearnEffect`, `LearnNextEffect`, `LearnAllEffects`, and
`IsHostile`, and `Potion.IsHostile`, read and write the same knowledge. `IsHostile` on an
ingredient reads its costliest effect, which is how a brew of it would decide. The wiki does not
say which effect the game reads.

## Poison on a weapon

Using a poison puts it on the weapon in the right hand, or the first held weapon. The HUD
refuses with a string setting when no weapon is held (`sPoisonNoWeaponMessage`), when the weapon
is a staff (`sPoisonUnableToPoison`), or when it still carries a poison
(`sPoisonAlreadyPoisonedMessage`). In the inventory menu, a poison the weapon can take
asks first, with Yes and No: `sPoisonConfirmMessage` and the weapon's name ("Do you want to
poison the Iron Dagger?"), or for a bow or crossbow `sPoisonBowConfirmMessage` and the poison's
name. Both texts end in "the ", so the name and a question mark follow. A favourites hotkey puts
the poison on without asking. Mod Poison Dose Count (entry point 83, the Concentrated Poison perk)
sets how many hits it lasts, with the poison bound as the item. Each landed or blocked melee swing,
not a bash, or arrow from that weapon spends one dose and applies the poison's effects to the
target. The poison sits on the wielded copy of the weapon, the best copy.

In the game a poison lasts 1 dose, then Mod Poison Dose Count, rounded down, at least 1.
Concentrated Poison multiplies by 2. The doses are kept on the weapon copy
([item copies](item-copies.md)). A dose is used only by a hit
that lands: the poison is cast on the target, the count drops by 1, and at 0 the poison goes. A miss
uses nothing. A blocked melee hit still applies the poison and uses a dose; a bash does not. NPCs
never poison their own weapons.
