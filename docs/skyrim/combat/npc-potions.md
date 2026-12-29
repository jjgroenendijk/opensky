---
type: Game Behaviour
title: NPC potions
description: Which potions and food an NPC drinks in a fight, when it drinks them, how long it waits, what a player sees and hears, and why an NPC never uses poison.
tags: [engine, combat, combat-ai, npc, items]
---

# NPC potions

An NPC in a fight drinks potions from its own inventory. The race needs the `Potion` equip slot.
Followers and all other NPCs follow the same rules, and a potion from the player is an ordinary
carried potion.

## Restoring

`Df` is the defensive multiplier of the [combat style](../formats/combat-style.md).

| Value | Drinks below, as a share of the maximum |
| --- | --- |
| `Health` | 0.5 × `Df` |
| `Magicka` | 0.25 + 0.15 × `Df` |
| `Stamina` | Never: the limit is 0 |

Example: `Df` 0.5 gives 25% `Health` and 32.5% `Magicka`. The same limits start
[healing spells](npc-casting.md#kinds-of-spells). Nothing reads `iAICombatRestoreHealthPercentage`.

In plain bleedout the test for `Health` always passes, so an NPC with a healing potion can drink it
there. An essential actor that is [down](../physics/ragdoll.md#bleedout) can use no item.

## Which effects count

A potion is sorted by its best rated effect that has a rule, as a [spell](../ai/ai-spell-use.md) is.

| Effect of the potion | Does an NPC drink it for this effect? |
| --- | --- |
| Restore Health, Fortify Health | Yes, below the `Health` limit |
| Restore Magicka, Fortify Magicka | Yes, below the `Magicka` limit |
| Invisibility | Always when the NPC flees. Otherwise when the target is more than 1,024 units away and the NPC fights in melee |
| Armour rating | It has a rule, but no vanilla potion has this effect |
| Ward, summon, cloak, light, bound weapon, reanimate | They have a rule, but no normal vanilla potion was found with one |
| Script effect | It has a rule, but its score is 0 in all vanilla records. Whether such a potion is ever drunk is not confirmed |
| Restore or Fortify Stamina | No. It gets a rating but has no rule for its use |
| Carry weight, any skill, regeneration of `Health`, `Magicka`, or `Stamina` | No |
| Resist fire, frost, shock, magic, or poison | No |
| Cure disease, cure poison, waterbreathing, waterwalking | No |
| Survival warmth and hunger | No |
| Poisons | Never |

Food is the same kind of record and passes the same tests. Food that restores `Health` counts: 129
vanilla records have this effect, and the survival conditions on the effect must pass. Food that
fortifies `Magicka` counts too, such as Elsweyr Fondue. Food with only `Stamina`, regeneration, or
hunger does not count.

Example: a bandit with little `Health` left carries cheese wheels (Restore Health, 15 points) and
beef stews (Fortify Stamina). In the fight it eats a wheel now and then, and gains 15 `Health` each
time. It never eats a stew.

The best [score](equipment.md#scores) is taken first. The effect's conditions must pass. The NPC
does not drink an item while this same item record is still active on it. The test is by potion, not
by effect: two different Restore Health potions do not block each other, and an instant potion never
blocks itself.

## How often

The [equipment choice](magic-choice.md#potions) first puts a potion in the potion slot, about once a
second. A healing potion must win its pass against the healing spells there. The potion loop then runs
the tests again.

- The NPC waits 3 s after each drink. It looks again every 0.25 s when it had nothing to drink.
- After a restore it waits before any other restore, by spell or potion: 15 s for `Health`, 10 s for
  `Magicka`. The pause starts when the [summed amount](#the-summed-amount) passes (limit + 0.25) × the
  maximum. It also starts, whatever the amount, when the chosen restore item stops being the NPC's
  equipped or selected combat item. Example: an NPC with a healing spell in its hand changes to a
  sword, and does not choose healing for 15 s.
- The stock is the only other limit.

### The summed amount

The sum counts what the item should give, not the points gained, so it also grows at full `Health`.
The amount comes from the effect that decides the kind of the item, without its taper:

- A potion or a fire-and-forget spell adds magnitude × duration at each use, with a duration of at
  least 1 s. 50 points at once add 50, and 5 points for 10 s add 50 too.
- A held heal counts magnitude × the seconds it has run on top of the sum. The game tests that after
  1 s and then every 0.25 s. At the end of the cast the whole is added to the sum.

The `Health` sum is not tested while the NPC is in bleedout. Each item has its own sum. It goes
back to 0 when it starts the pause, or when the NPC gets a new item in that hand or potion slot.
Time alone never lowers it.

### One pause

A fighter has one restore pause for `Health` and `Magicka`, spells and potions together. So the 15 s
after healing also block a `Magicka` potion. The value that caused the pause only gives its length.
A new pause replaces the old one, also when it ends earlier.

Example: an NPC has 13 s of a `Health` pause left and puts its `Magicka` spell away. Now it has 10
s left.

## What is seen

Drinking needs no free hand and no permission of the animation. It runs beside the movement and the
attack, so the NPC can drink while it attacks, blocks, casts, or flees. That it can also drink
during a stagger is not confirmed.

- There is no drinking animation and no message. All effects of the potion start at once on the
  drinker, and one potion is removed.
- The potion's own drinking sound does not play for an NPC. Only the player gets it.
- The magic effect's own hit sound plays at the drinker's body. In vanilla only Restore Health has
  one: the Restoration healing sound. It also shows the healing glow.
- Magicka potions, invisibility potions, and food are silent.

## Poison, and drinking outside a fight

An NPC never puts poison on its weapon. Only the player's menu does that. When a script makes an NPC
equip a poison, nothing happens. A carried poison is never chosen in a fight either.

No rule was found that makes an NPC drink by itself outside a fight. A script or an equip order does
make it drink.
