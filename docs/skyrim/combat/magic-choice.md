---
type: Game Behaviour
title: Magic in the equipment choice
description: Which tests a spell, scroll, staff, shout, potion, or torch must pass in an NPC's equipment choice, the ranges and budgets it uses, which hand it gets, and a worked example of a mage.
tags: [engine, combat, combat-ai, npc, magic]
---

# Magic in the equipment choice

The [equipment choice](equipment.md) puts weapons, spells, scrolls, staffs, shouts, and potions in
one list. This page gives the rules that only the magic items and the torch have.

## Tests of an item

The list is built with few tests. One effect needs a [rule for its
use](../ai/ai-spell-use.md#the-spell), and three rows have none. The skill must be high enough, the
race must have the slot, and the cost must be at most the *maximum* `Magicka`.

In a pass, each item then goes through these tests. The ideal set and the use-now set both run them.

```mermaid
flowchart TD
    A["Next item of the class, best score first"] --> B{"Slot free, and a copy left?"}
    B -- no --> Z["Skipped"]
    B -- yes --> C{"Range test"}
    C -- fails --> L["Goes on the later list"]
    C -- passes --> D{"Test of its own kind"}
    D -- fails --> X["Out for this whole choice"]
    D -- passes --> E{"Cost within the budget?"}
    E -- no --> T["Goes on the too dear list"]
    E -- yes --> Y["Taken"]
```

The too dear list does not run the test of the kind again. The tests run once more, with more of
them, when the item is about to be [used](npc-casting.md#kinds-of-spells).

## The test of each kind

| Term | Meaning |
| --- | --- |
| Can pay | One cost is below the present `Magicka`, or the present charge of a staff. Scrolls and potions skip it |
| Not active | The same spell is not active on the receiver: the caster for a Self spell, else the combat target. Concentration spells skip it |
| Conditions | The conditions of the deciding effect pass, and the effect type's own check passes |
| Reachable | The range is not below the noted [unreachable distance](../ai/navigation-off-mesh.md#combat-paths), and the target is inside the [combat area](combat-area.md) made larger by that range |
| Pause over | 30 s have passed since the last spell of this kind |

Only restore, ward, and invisibility pass while the NPC flees.

| Kind | Test |
| --- | --- |
| Attack spell, weapon, stagger | Nothing else |
| Restore | Its own pause is over (15 s `Health`, 10 s `Magicka`), can pay, not active, conditions, and the value is below its [limit](npc-potions.md#restoring). In plain bleedout `Health` always passes |
| Ward | `Magicka` above half, not active, conditions, and the two ward tests below |
| Armour | Can pay, not active. The target holds an item with a range, or fights with bare hands. An armour of 30 s or more passes at any distance. A shorter one needs a distance below the target's range + radii + 256 |
| Cloak | Can pay, not active, and a distance below effect area × 22 + 128. Farther away it passes only with 30 s or more, when the target's own preferred distance is below that limit |
| Bound weapon | Can pay, not active, conditions, reachable. Its score without the fixed 100,000 beats the best attack item. The distance is below the weapon's range + 1,024 |
| Summon | Pause over, can pay, not active, conditions. Up to 30 s: the target was seen in the last 3 s. Longer: the group detects the target now |
| Reanimate | The caster is not reanimated itself, pause over, can pay, not active. A dead body within 1,024 units must pass the conditions. The highest level wins |
| Light | Only while searching: can pay, not active, dark |
| Invisibility | Can pay, not active. It always passes when the NPC flees. Otherwise the target is farther than 1,024 units, the best attack item is a melee one, and the target is reachable |
| Paralysis | Pause over, can pay, not active, conditions. The distance is below the larger of both fighters' ranges + 384 |
| Disarm | Pause over, can pay, conditions. The target holds a weapon that can be disarmed. The distance is below the weapon's range + 256 |
| Turn undead, banish, command | Can pay, not active, conditions |
| Script effect | The same, and its own pause is over |
| Shout | The test of its effect's kind. The voice recovery left is at most 5 s |
| Scroll, staff, potion | The test of its effect's kind |
| Torch | A held torch passes. Another one needs the [dark test](equipment.md#scores) |

A duration is that of the [deciding effect](../ai/ai-spell-use.md#the-spell).

No rule counts the live summons. Only the pause and "not active" stop a second one.

**The ward tests.** The choice looks for no threat. The [threat](npc-casting.md#kinds-of-spells)
counts only when the cast starts. Instead:

- the hostile item that the target holds must reach the caster, with the radii + 384 units added;
- a ward up to 15 s, which every concentration ward is, needs a target that faces the caster within
  60 degrees to each side;
- a ward of 15 to 30 s needs a target seen in the last 3 s;
- a longer ward needs a target that the caster's group detects now.

## Ranges

The delivery alone decides the range. A concentration spell follows the same rule as any other. A
staff uses its enchantment, a scroll its spell, and a shout the spell of its highest word slot.

| Delivery | Minimum | Maximum | Best |
| --- | --- | --- | --- |
| Self, Touch | 0 | 0 | 0 |
| Target actor, target location | 0 | 4,096 | 3,072 |
| Aimed | below | below | below |

A maximum of 0 means that the item has no range. It is never too close and never out of reach, and
no radii are added. So a touch spell has no distance rule in the choice.

An aimed spell uses its costliest effect that has a projectile. Without a projectile it has no
range.

1. The base is the projectile's range when it is a hitscan or a flame, or has no gravity. Otherwise
   the base is `speed² / (world gravity × projectile gravity)`. A lobber counts its gravity as 1.
2. Maximum = 0.9 × base, at most 4,096.
3. Minimum = 256 when the maximum is above 1,024, else 0. A larger explosion radius raises it. It is
   then at most maximum − 256, and at least 0.
4. Best = minimum + 0.75 × (maximum − minimum).

| Example | Minimum | Maximum | Best |
| --- | --- | --- | --- |
| Firebolt: range 10,000, no gravity | 256 | 4,096 | 3,136 |
| Flames: range 768 | 0 | 691.2 | 518.4 |

## Cost and budget

| Kind | Cost | Budget |
| --- | --- | --- |
| Spell | The full cost for this caster, with its skill and cost perks | The present `Magicka` |
| Concentration spell | The same cost × the minimum cast time of the [deciding rule](../ai/ai-spell-use.md#each-effect) | The present `Magicka` |
| Staff | The charge of one use | The charge |
| Scroll, potion | None | The count of copies |
| Shout | None | None |

The cost is worked out when the list is built, and kept until the next rebuild. The skill of an NPC
multiplies it by `0.5 × (1 − √(0.005 × skill))`: skill 25 gives 0.323 of the base cost.

The [two sets](equipment.md#two-sets) give the factors of the budget test.

## Slots

The slot is the equip type of the record.

- `EitherHand` gives one entry for each hand. `BothHands` needs both hands free.
- Shouts and voice spells use `Voice`, and potions the potion slot.
- Of the vanilla scrolls, 14 use `BothHands` and 90 use `EitherHand`. Of the staffs, 22 use
  `EitherHand` and 71 `RightHand`.

Which hand an `EitherHand` spell gets:

| Situation | Hand |
| --- | --- |
| Both hands free | The left copy comes first at equal scores. A copy already held has +0.1, so it stays in its hand |
| Beside a sword that scored higher | The left hand |
| It scored higher than the sword | The left hand in pass 4. Its second copy can take the right hand in pass 7, before the sword |
| Beside another spell | The free hand |

The −0.01 for the left hand counts only for melee entries. Only a spell of the attack class can fill
both hands, because only pass 7 takes more than one item. The budget must pass again after the first
cost came off.

A torch takes the left hand, from its light record. It is in the Guard class, so it competes with a
shield and a short ward, and only one of them is taken. It comes before a second sword or a second
spell, because those wait for pass 7.

## Potions

A potion competes in the same passes. Its class is that of its best effect, mostly Restore. Pass 1
takes only one Restore item, so a healing potion and a healing spell compete by score, and only the
better one is chosen. The potion has a slot of its own, so it never takes a hand from a weapon.

The choice does not drink the potion: it puts it in the potion slot, with no minimum hold. The
[potion loop](npc-potions.md#how-often) runs the tests again and drinks it.

## Putting it in the hand

A slot may change only when the animation state allows it. While the weapons are drawn, the minimum
hold of the old item must also be over, and the old item may not be in use.

- **Spell**: equipped at once. The old item is removed directly, with no wait for its animation. The
  NPC is then told to draw, and the spell's loop waits only until the hands are drawn.
- **Shout**: selected at once, with no draw.
- **Staff, scroll**: the normal equip path of an item, like a weapon. The loop also waits until a
  pending equip is done.
- A spell that the hand already holds is not equipped again.
- The hand of a [used-up scroll](npc-casting.md#staffs-and-scrolls) stays empty until the next
  choice.

Each hand then runs its own [cast loop](npc-casting.md#two-hands).

## Example: a mage

All skills are 25, `Magicka` is 150, and the target has a sword of reach 141. The numbers follow from
the rules and were not watched in play.

| Item | Class | Score | Cost |
| --- | --- | --- | --- |
| Firebolt | Attack | 28.75 × 2 = 57.5 | 13.3 |
| Lesser Ward | Guard | 40 × 3 = 120 | about 16.5 |
| Healing | Restore | 10 × 3 + 3 = 33 | 3.9 |
| Oakflesh | Long effect, 60 s | 120 × 60 = 7,200 | 33.3 |
| Iron Dagger | Attack | 4 × 1.3 = 5.2, before the skill | none |

At 1,500 units, with full `Health` and no Oakflesh active:

1. Healing fails, because `Health` is not low.
2. Oakflesh takes the left hand in pass 3, and Firebolt the right hand in pass 4.
3. The ward finds no slot. It would fail anyway: 1,500 is above 141 + 28 + 384 = 553.
4. Once Oakflesh is active and its 3 s hold is over, Firebolt fills both hands.

At 150 units, with Oakflesh active:

1. Firebolt is too close and keeps a tenth, 5.75. The dagger has about 5.2. The one already held
   gets +0.1, so either can win pass 4.
2. Pass 5 puts the ward in the other hand, when that hand is free for it, `Magicka` is above half,
   and the target faces the mage within 60 degrees.
3. Without the ward, pass 7 fills the other hand with the next attack item.
4. With `Health` below its limit, Healing takes the left hand first, in pass 1.
