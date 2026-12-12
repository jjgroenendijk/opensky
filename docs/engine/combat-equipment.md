---
type: Engine
title: Combat equipment choice
description: How an NPC's combat AI lists the items it can use, scores them, and fills its hands
  and voice during a fight.
tags: [engine, combat, ai, inventory]
---

# Combat equipment choice

In a fight, each NPC keeps a list of usable items. It scores every item and picks what goes in
each hand and in the voice. A sword and a shield, two daggers, or a bow are all results of this
choice.

## When it chooses

- The list is built when the fighter's combat data starts. Some changes mark it for a full
  rebuild at the next update.
- The first update scores the items and chooses at once. After that the fighter scores every item
  and chooses again every 1.0 s.
- Before each choice, an item the AI thinks it equipped is dropped from its record when the actor
  no longer holds it in that slot. So a disarm or a script unequip is noticed within 1 s.
- A chosen item keeps its slot for a minimum time before the AI may replace it:

| Kind | Minimum hold |
| --- | --- |
| Melee or ranged weapon, staff, torch | 5 s |
| Shield, or the left-hand block entry | 5 s |
| Spell, shout | 3 s |
| Potion, scroll | 0 s |

A disarmed actor looks for a weapon to pick up after 2 s, at least 384 units from its target,
within a search distance of 512 to 2,048 units
([race data](../formats/race-data.md)).

## Which items it lists

The candidates come from the actor's inventory, its spells (its own, its base record's, and its
race's), the shouts in the base `NPC_` spell list, and the default unarmed weapon.

| Kind | Rule |
| --- | --- |
| `SPEL` | Spell type 0 (spell) or 5 (poison) only; no powers, abilities, or diseases |
| `SCRL` | Its slot must pass the race check |
| `ARMO` | Shields only |
| `LIGH` | Torches; the slot must pass the race check |
| `ALCH` | The `Potion` slot must pass the race check |
| `SHOU` | The highest word slot with a spell; no unlock check; only while the voice recovery left is at most 5 s; the slot is `Voice` |
| `WEAP` bow or crossbow | One entry for each carried `AMMO` of its kind, arrows or bolts; no ammo, no entry |
| `WEAP` staff | Needs an enchantment |
| `WEAP` other | A melee entry |

A weapon enters only when its second flags have no "player only" bit (`0x1`) and the race's `VNAM`
has the bit of the weapon's animation type
([actor records](../formats/actors.md#other-race-fields-in-the-game)). A weapon with "not used in
normal combat" (`0x40`) enters, but scores 0.

A race whose `VNAM` allows any melee type (bits 1 to 6) also gets a left-hand block entry: block
with an empty or weapon hand, no shield. It sits in `LeftHand` and scores 1.0.

## Scores

A weapon, unarmed included:

```text
score = damage × speed × speedFactor × CSGD mult
```

- `damage` is the weapon's damage for this actor, with its skills and perks, at full health and
  full condition. Unarmed uses the default unarmed weapon.
- `speedFactor` is 0.2 for a bow or crossbow, else 1.
- The `CSGD` multiplier is unarmed, ranged (bow and crossbow), or melee
  ([combat style](../formats/combat-style.md#the-general-block)).
- Unarmed is multiplied by 0.2 more when the race's `VNAM` allows any melee type.
- A bound weapon (second flags `0x2000`) gets +100,000, so it always wins.
- A melee entry in `LeftHand` gets −0.01, so the right hand wins a tie.

A spell, staff, or shout takes its caster's rating times the magic, staff, or shout multiplier.
A staff is never a melee entry. A shield scores `armour rating × 0.01 × Block × 0.01`, and a torch
`Block × 0.01`.

Weapons, spells, staffs, and shouts double when the target is more than 1,024 units away.

Then each item is checked against the target's distance. Each item has a range:

| Item | Minimum | Maximum | Best |
| --- | --- | --- | --- |
| Melee, shield, torch | 0 | reach + 256 | 0.75 × reach |
| Bow, crossbow | see below | min(0.9 × ballistic range, 4,096) | min + 0.75 × (max − min) |

A bow's ballistic range comes from its projectile's speed and gravity. Above a maximum of 1,024
its minimum is at least 256; an explosion radius raises it; it stays between 0 and max − 256.

- Out of reach, beyond the maximum plus both radii: `score × 0.1 × (max + radii) / distance`. An
  equipped item may reach 384 units further first.
- Too close, nearer than the minimum plus both radii: `score × 0.1`. An item not equipped must be
  256 units further out to avoid it.
- An equipped item gets +0.1.

Example: a bandit holds an iron sword (damage 7, speed 1) and carries a hunting bow (damage 7,
speed 0.9375) with arrows. Its style weighs melee 1 and ranged 1, and the two radii add up to 40.
The sword's maximum is 141 + 256 = 397, with 141 the sword's reach.

- At 150 units, the sword scores 7 + 0.1 = 7.1. The bow scores about 1.3, and it is too close, so
  it keeps a tenth: 0.13. The bandit keeps the sword.
- At 2,000 units, both scores double. The held sword is out of reach even with its 384 units more:
  14 × 0.1 × 437 / 2,000 + 0.1 ≈ 0.41. The bow scores 2.6. The bandit draws the bow.

## Slots

Each slot in the race's `QNAM` list gets one bit. `BothHands` takes the bits of `LeftHand` and
`RightHand`.

- A slot without parents passes when it is in `QNAM`. A slot with parents passes when all of them
  pass (with its "use all parents" flag) or any one passes (without it).
- `EitherHand` (no "use all parents", two parents) splits the entry into one copy per hand. The
  left copy gets the −0.01.
- The unarmed weapon takes the race's `UNES` slot. Without `UNES` the actor has no unarmed entry.
- Race flag `0x40000000` turns a staff's `RightHand` slot into `EitherHand`. With it and the
  combat style's `DATA` flag `0x04`, every melee weapon in `RightHand` becomes `EitherHand`,
  unarmed included.

The items are tried in groups, each sorted by score:

1. spells, staffs, scrolls, shouts, and potions rated 30 or more;
2. weapons, and the other spells and the like;
3. shields and torches;
4. one more weapon or spell;
5. the left-hand block entry, at most one.

An item is taken when none of its slot bits is taken yet. So a two-handed weapon or a bow
(`BothHands`) leaves no room for a shield. A right-hand sword leaves `LeftHand` for a shield, a
torch, a spell, or a second weapon, and the left copy of a second sword competes with the shield
by score.

An item that costs magicka or staff charge is taken when the budget is above the cost times
`fCombatInventoryResourceDesiredRequiredMult` (2), or the cost is below the regeneration times
`fCombatInventoryResourceRegenTime` (3 s). The cost then comes off the budget for later items. The
pick of what to use now follows the same rule with `fCombatInventoryResourceCurrentRequiredMult`
(1).

A staff's budget is the charge of the hand it is equipped in. When the actor holds exactly one of
that staff and it is equipped in the other hand, that hand's charge counts. Otherwise the budget
has no limit, so a staff that is not equipped always passes. Charge does not regenerate, so the
regeneration test never passes for a staff.

An empty staff is not unequipped at once. At the next choice after its 5 s hold, a staff with
charge at most twice its cost fails the test, and its slot goes to the next best item, equipped the
normal way. The use-now pick drops it as soon as the charge is at most one cost. Once it is
unequipped, its budget has no limit again, so the actor may take it back later.

A staff in the right hand holds the `RightHand` bit, so the right hand fires the staff and a spell
can only go in the left hand. In group
2, an item below 10% of the best item taken is added only for range the others lack.

Example: a bandit with two iron swords, a race with `0x40000000`, and a style with flag `0x04`.
Each sword has a right and a left copy. The first right copy scores 7.1 (equipped) and takes
`RightHand`; the left copy of the second scores 6.99 and takes `LeftHand`, so the bandit dual
wields. With a style without `0x04`, the swords stay `RightHand`, the second finds its slot taken,
and the left hand gets the block entry.

## Changing what is held

Each choice is compared with what the actor holds in each slot. The default unarmed weapon counts
as nothing held.

- When the slot should hold nothing, the slot is unequipped.
- Otherwise the item is equipped through the normal equip path: queued, not forced, and with its
  sounds. Then the actor is told to draw its weapons, so the new item is drawn the normal way, not
  swapped in at once.
- Because the equip is not forced, a scripted `EquipItem` with prevent removal most likely keeps
  its item. This is not confirmed.

No teammate check was found in this step. Whether an outfit item can be replaced, what an NPC
holds out of combat, and which events rebuild the item list are not confirmed.

## Where OpenSky differs

- OpenSky picks a weapon when the actor loads
  ([actor resolution](actor-resolution.md#carried-items)), then every second in a fight with
  the range terms. It scores melee weapons, bows, and crossbows only: no spells, staffs,
  shields, torches, potions, or shouts. A weapon's damage is its own, without the actor's skills
  and perks, and a bow's longest shot is 4,096 units, as for every vanilla arrow.
- The race's `VNAM` type bits and the hands of its `QNAM` slots leave a weapon out, as in the
  game. The race rule also checks that `UNES` passes `QNAM`, but the choice has no unarmed entry to
  leave out; every vanilla race passes. The left-hand block entry is not used.
- With race flag `0x40000000` and style flag `0x04`, the second-best one-handed melee weapon goes
  in the left hand when no worn shield holds it. The game would weigh that weapon against the
  shield by score. Two copies of one weapon are not split across the hands.
