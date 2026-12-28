---
type: Game Behaviour
title: Combat equipment choice
description: How an NPC's combat AI lists the items it can use, scores them, and fills its hands and voice during a fight.
tags: [engine, combat, ai, inventory]
---

# Combat equipment choice

In a fight, each NPC keeps a list of usable items. It scores every item and picks what goes in
each hand and in the voice. A sword and a shield, two daggers, or a bow are all results of this
choice.

## When it chooses

- The list is built when the fighter's combat data starts. The table below gives what rebuilds it.
- The first update scores the items and chooses at once. After that the fighter scores every item
  and chooses again every 1.0 s.
- There is no wait at the start of a fight. The choice, the drawing, and the movement run beside
  each other from the first combat update, so an NPC draws while it is already moving. It draws
  the items of this first choice. A seated NPC gets up first.
- Before each choice, an item the AI thinks it equipped is dropped from its record when the actor
  no longer holds it in that slot. So a disarm or a script unequip is noticed within 1 s.
- A chosen item keeps its slot for a minimum time before the AI may replace it:

| Kind | Minimum hold |
| --- | --- |
| Melee or ranged weapon, staff, torch | 5 s |
| Shield, or the left-hand block entry | 5 s |
| Spell, shout | 3 s |
| Potion, scroll | 0 s |

A change also waits until the animation graph allows it, the held item is not in use, and no attack
is running.

| Event | Rebuilds the list at the next update? |
| --- | --- |
| An item is added, removed, or picked up. So also a drop, a disarm, and a used-up item | Yes |
| A spell or shout is added or removed | Yes |
| The [combat style](../formats/combat-style.md#actors) of the actor changes | Yes |
| A new target | No |
| A change in detection | No |

The same rules hold for a teammate, a summon, and a guard. No test for any of them was found. Two
states limit the list:

- an essential actor that is [down](../physics/ragdoll.md#bleedout) can use no item;
- an invisible melee fighter may use only melee weapons, a shield, and a torch.

A disarmed actor looks for a weapon to pick up after 2 s, at least 384 units from its target,
within a search distance of 512 to 2,048 units
([race data](../formats/race-data.md)).

## Which items it lists

The candidates come from the actor's inventory, its spells (its own, its base record's, and its
race's), the shouts in the base `NPC_` spell list, and the default unarmed weapon.

| Kind | Rule |
| --- | --- |
| `SPEL` | Spell type 0 (spell) or 5 (poison) only; no powers (2), lesser powers (3), abilities, or diseases. The actor's skill must reach the minimum skill of the school of every effect |
| `SCRL` | Its slot must pass the race check |
| `ARMO` | Shields only |
| `LIGH` | Torches; the slot must pass the race check |
| `ALCH` | The `Potion` slot must pass the race check, and one effect needs a [rule for its use](npc-potions.md#which-effects-count). It goes in the potion slot, and the [potion loop](npc-potions.md#how-often) drinks it |
| `SHOU` | The highest word slot with a spell; no unlock check; only while the voice recovery left is at most 5 s; the slot is `Voice` |
| `WEAP` bow or crossbow | One entry for each carried `AMMO` of its kind, arrows or bolts; no ammo, no entry |
| `WEAP` staff | Needs an enchantment |
| `WEAP` other | A melee entry |

An item with a cost is listed when the cost is at most the maximum of what pays for it. The cost is
kept until the list is built again ([magic in the choice](magic-choice.md#cost-and-budget)).

A weapon enters only when its second flags have no "player only" bit (`0x1`) and the race's `VNAM`
has the bit of the weapon's animation type
([actor records](../formats/actors.md#other-race-fields-in-the-game)). A weapon with "not used in
normal combat" (`0x40`) enters, but scores 0.

One entry is made for each kind of item, not for each copy. The stack count only limits how often
the entry can be taken, so two iron swords can fill two hands. The choice names no particular copy,
so the better tempered one is not picked on purpose. A staff copy with too little charge is taken
off the count.

A vanilla NPC never uses a power or a lesser power, such as Battle Cry or Berserker Rage, by its own
choice in a fight. No other combat step casts one. A package or a script can still do it.

A race whose `VNAM` allows any melee type (bits 1 to 6) also gets a left-hand block entry: a block
with no shield. It fits only in `LeftHand` and scores 1.0. The right hand must hold a melee weapon
that is not a dagger and not a fist, and the NPC must not flee.

## Scores

A weapon, unarmed included:

```text
score = damage × speed × speedFactor × CSGD mult
```

- `damage` is the weapon's damage for this actor, with its weapon skill and the melee and unarmed
  damage bonuses on the actor, at full health and full condition. Unarmed uses the default unarmed
  weapon.
- These do not change the score: perks, tempering, an enchantment and its charge, a poison on the
  weapon, the damage of the ammunition, and the target's armour. Perks act in the real hit.
- `speedFactor` is 0.2 for a bow or crossbow, else 1.
- The `CSGD` multiplier is unarmed, ranged (bow and crossbow), or melee
  ([combat style](../formats/combat-style.md#the-general-block)).
- Unarmed is multiplied by 0.2 more when the race's `VNAM` allows any melee type.
- A bound weapon (second flags `0x2000`) gets +100,000, so it always wins.
- The multipliers come from a copy of the style, so a change of the style can reach the scores
  [later](../formats/combat-style.md#actors).
- A melee entry in `LeftHand` gets −0.01, so the right hand wins a tie.

A spell, staff, or shout takes its caster's rating times the magic, staff, or shout multiplier.
A staff is never a melee entry. The other items:

| Item | Score | Cost |
| --- | --- | --- |
| Scroll | The spell rating, with no style multiplier | None. One scroll is used up when the spell leaves |
| Potion | The spell rating, with no style multiplier | None. One potion |
| Shield | Record armour rating × 0.01 × `Block` × 0.01 | None |
| Torch | `Block` × 0.01 | None |

The record armour rating is 100 times the shown number. Example: an iron shield, shown as 20, with
`Block` 15 scores 3.0.

A bow, crossbow, spell, scroll, staff, or shout doubles when its own maximum range is above 1,024
units. The distance to the target plays no part in this, and a melee weapon never doubles.

A torch that is held stays usable, with no test of the light, as long as the NPC does not flee. A
torch that is not held is tested at each choice. It is usable when it is dark:

- Outdoors, the game adds the red, green, and blue of the weather's Ambient colour, each 0 to 1. The
  colour is already blended for the hour and for a change of the weather, and a flash of lightning
  raises it. Sunlight does not count. It is dark below 1.2 after 20:00 or before 6:00, and below 0.6
  at other times.
- Indoors, the game uses the light on the middle of the actor's body, from the lights near it and the
  cell's ambient light. It is the light that [detection](../ai/detection.md) starts from, times 100
  and at most 100, and an NPC's is at most 2 s old. It is dark below 40.
- It is never dark in a cell with the Public Area flag or with an owner, or whose encounter zone has
  an owner.
- Any Night Eye on the actor takes 3 off the light. So outdoors it is then always dark.

Then each item is checked against the target's distance. "Out of reach" uses the smaller of the
distance now and the distance predicted 1 s ahead, and "too close" the larger. The movement predicts
only [0.5 s ahead](movement.md#the-predicted-distance). Each item has a range:

| Item | Minimum | Maximum | Best |
| --- | --- | --- | --- |
| Melee, shield, torch | 0 | reach | 0.75 × reach |
| Bow, crossbow | see below | min(0.9 × ballistic range, 4,096) | min + 0.75 × (max − min) |
| Spell, scroll, staff, shout | [By the delivery](magic-choice.md#ranges) | | |

A bow's ballistic range comes from its projectile's speed and gravity. Above a maximum of 1,024
its minimum is at least 256; an explosion radius raises it; it stays between 0 and max − 256.

- Out of reach, beyond the maximum plus both radii: `score × 0.1 × (max + radii) / distance`. For a
  melee item, 256 is added to the maximum in this rule only. An equipped item may reach 384 units
  further first.
- Too close, nearer than the minimum plus both radii: `score × 0.1`. An item not equipped must be
  256 units further out to avoid it.
- An equipped item gets +0.1. At the first choice of a fight every item gets it, so it changes
  nothing.

Example: a bandit holds an iron sword (damage 7, speed 1) and carries a hunting bow (damage 7, speed
0.9375) with arrows. Its style weighs melee 1 and ranged 1, and the two radii add up to 40. The bow
scores 7 × 0.9375 × 0.2, doubled for its range, which is about 2.6. The sword's reach
is 141, so in the rule above it counts as 141 + 256 = 397.

- At 150 units, the sword scores 7 + 0.1 = 7.1. The bow is too close, so it keeps a tenth: 0.26. The
  bandit keeps the sword.
- At 2,000 units, the held sword is out of reach even with its 384 units more:
  7 × 0.1 × 437 / 2,000 + 0.1 ≈ 0.25. The bow scores 2.6. The bandit draws the bow.

## Slots

Each slot in the race's `QNAM` list gets one bit. `BothHands` takes the bits of `LeftHand` and
`RightHand`.

- A slot without parents passes when it is in `QNAM`. A slot with parents passes when all of them
  pass (with its "use all parents" flag) or any one passes (without it).
- `EitherHand` (no "use all parents", two parents) splits the entry into one copy per hand. The
  left copy gets the −0.01.
- The unarmed weapon takes the race's `UNES` slot. All 171 vanilla races have one (table below).
- Race flag `0x40000000` turns a staff's `RightHand` slot into `EitherHand`. With it and the
  combat style's `DATA` flag `0x04`, every melee weapon in `RightHand` becomes `EitherHand`.
  The rule covers bare hands too, but every vanilla race with the flag has `BothHands` there.
- A spell with the `EitherHand` slot needs no race flag: it has an entry for each hand. So a mage
  holds the same spell twice when it is the best attack item and the resource test passes twice.
  This is common.

| `UNES` | Races | Examples |
| --- | --- | --- |
| `BothHands` | 77 | All playable races |
| `RightHand` | 71 | Animals, dragons, spriggans |
| `EitherHand` | 20 | Draugr, giants, falmer, hagravens, skeletons |
| `LeftHand` | 3 | Flame atronach, storm atronach, ash guardian |

So a human fights with bare hands only when both hands are free. The bare hand of a draugr can fill
the left slot beside a weapon, before the empty-hand block does.

39 vanilla races have the flag `0x40000000`: all playable races with their vampire and child
versions, Elder, Astrid's Nord race, Afflicted, `SkeletonRace`, Snow Elf, the vampire lord, three
Dawnguard races (Boneman, black skeleton, `DLC1NordRace`), Miraak, `ManakinRace`, `DefaultRace`, and
`TestRace`. The other 132 do not, for example draugr, dremora, falmer, dragon priest, hagraven,
giant, atronachs, rieklings, and ash spawn. 38 combat styles have the flag `0x04`. The draugr melee
styles are among them, but the draugr race lacks the race flag, so a draugr does not dual wield by
this rule.

Of the spell records of the type spell, 471 use `EitherHand`, 125 `LeftHand`, 54 `RightHand`, and 37
`BothHands`.

### Classes and passes

Every item belongs to one class. The 30 s below is the duration of the effect, and a concentration
spell counts as duration 0.

| Class | What is in it |
| --- | --- |
| Restore | Restore `Health`, `Magicka`, or `Stamina` |
| Long ward | A ward of 30 s or more |
| Long effect | Armour, bound weapon, cloak, invisibility, stagger, reanimate, summon, and script effects of 30 s or more. Paralysis of 10 s or more. Turn undead, banish, and command of 30 s or more, or with duration 0. Disarm and light always |
| Attack | Melee weapons, bare hands, bows, crossbows, and attack spells, scrolls, staffs, and shouts. Script effects shorter than 30 s |
| Guard | Shield, torch, and a ward shorter than 30 s |
| Short effect | The kinds of the long effect when shorter |
| Empty-hand block | The left-hand block entry |

The passes run in this order. Each takes the best score first. An item must also pass the range test
below, then the [test of its own kind](magic-choice.md#tests-of-an-item), and then the budget. A
healing potion and a healing spell are both Restore, so only one of them is taken.

| Pass | Class | How many it may take |
| --- | --- | --- |
| 1 | Restore | 1 |
| 2 | Long ward | 1 |
| 3 | Long effect | 1 |
| 4 | Attack | 1 |
| 5 | Guard | 1 |
| 6 | Short effect | 1 |
| 7 | Attack again | All that still fit, such as a second sword, a spell beside a sword, or a shout |
| 8 | Empty-hand block | All that still fit |

An item is skipped when one of its slot bits is taken, or when no copy is left. Spells have no limit
of copies. So a two-handed weapon or a bow (`BothHands`) leaves no room for a shield. A right-hand
sword leaves `LeftHand` for a shield, a torch, a spell, or a second weapon. There is no limit on the
number of items: the slots are the limit. A human holds at most 4, for the right hand, the left
hand, the voice, and the potion slot.

Equal scores have a fixed order. The item with the higher form ID comes first. For one item with a
copy for each hand, the left-hand copy comes first, but a left-hand melee copy has lost 0.01. Each
place further down the item list also loses 0.0001.

**The range test.** An item must also be of use at the present distance. The game keeps a distance
limit. The **near border** is the [target's range](equipment-movement.md#the-targets-range) plus
both radii plus 512 units. The limit is 0 when the smaller of the distance now and the predicted
distance is below the near border. Otherwise the limit is the near border itself. An item passes at
once when it has no range, when no attack item has been counted yet, or when its maximum range is at
least the smallest best range of the attack items counted so far. Otherwise it needs all of these:

- it is an attack item;
- its maximum range reaches the distance limit;
- its score is at least 0.1 × the sum of the scores counted so far.

An item that fails goes on a later list. That list is tried after pass 8, when a slot is still free.

### Two sets

The game works out two sets each second, one after the other:

| | Ideal set | Use-now set |
| --- | --- | --- |
| Range terms in the score | No | Yes |
| Bonus for a held item | +0.1 | +0.1 |
| Budget needed for an item with a cost | `fCombatInventoryResourceDesiredRequiredMult` (2) × the cost | `fCombatInventoryResourceCurrentRequiredMult` (1) × the cost |
| Distance limit | 0 | 0, or the near border |

The use-now set is what the NPC equips. The ideal set is never equipped: it only
[guides the movement](equipment-movement.md).

An item that costs magicka or staff charge is taken when the budget is above the cost times the
factor in the table, or when the cost is below the regeneration times
`fCombatInventoryResourceRegenTime` (3 s). The cost then comes off the budget for later items. An
item that is too dear goes on a last list. It can still be taken at the very end, when its slot is
free and nothing else was taken that uses the same resource.

Example: an NPC has an iron sword (score 7) and Firebolt (rating 28.75, doubled to 57.5). These
numbers follow from the rules and were not watched in play.

| Distance | Result |
| --- | --- |
| Far away | Firebolt in one hand, and the same Firebolt in the other hand if `Magicka` allows both |
| Nearer than 512 + radii, spell not held | The spell keeps a tenth: 5.75. The sword goes in the right hand, the spell in the left |
| Nearer than 256 + radii, spell held | The same |

With two different spells, the better one is taken first. It fills both hands before the weaker one
gets a hand.

A staff's budget is the charge of the hand it is equipped in. When the actor holds exactly one of
that staff and it is equipped in the other hand, that hand's charge counts. Otherwise the budget
has no limit, so a staff that is not equipped always passes. Charge does not regenerate, so the
regeneration test never passes for a staff.

An empty staff is not unequipped at once. At a choice after its 5 s hold, a staff with charge at
most one cost fails the test, and its slot goes to the next best item, equipped the normal way. The
ideal set drops it already at twice the cost. Once it is unequipped, its budget has no limit again,
so the actor may take it back later.

A staff in the right hand holds the `RightHand` bit, so the right hand fires the staff and a spell
can only go in the left hand.

Example: a bandit with two iron swords, a race with `0x40000000`, and a style with flag `0x04`.
Each sword has a right and a left copy. The first right copy scores 7.1 (equipped) and takes
`RightHand`; the left copy of the second scores 6.99 and takes `LeftHand`, so the bandit dual
wields. With a style without `0x04`, the swords stay `RightHand`, the second finds its slot taken,
and the left hand gets the block entry.

## Changing what is held

Each choice is compared with what the actor holds in each slot. The default unarmed weapon counts
as nothing held.

- When bare hands or the empty-hand block is chosen for a hand, that hand is emptied. When nothing at
  all is chosen for it, the old item stays.
- Otherwise the item is equipped through the normal equip path: queued, not forced, and with its
  sounds. Then the actor is told to draw its weapons, so the new item is drawn the normal way, not
  swapped in at once.
- A spell or a shout does not take this path. A spell is [equipped
  directly](magic-choice.md#putting-it-in-the-hand), and a shout is only selected.
- The equip is not forced, which decides what happens to an item with "prevent removal".

When only the left hand changes, the right weapon is not put away. The left hand type changes, and
the Force Equip action plays. On foot, beside a melee weapon, a shield, a torch, a one-handed weapon,
a staff, or a spell plays the idle `WeapOutLeftReplaceForceEquip`, and an empty hand plays
`WeapSoloEquip`, which has no clip. A draugr has an idle of its own, `ForceEquipNoWeapChange`. When
the right hand changes too, the idle for the right hand plays. A dead, knocked down, or seated actor
skips Force Equip.

### Items that a script holds in place

A script can put an item on with "prevent removal". The choice never tests that mark. It counts only
when the item is taken off:

| Marked item, and what the choice wants | Result |
| --- | --- |
| A weapon, spell, torch, or shield in a hand, and a new weapon, spell, or torch | The old one is not taken off, but the new one is equipped all the same |
| An item in a hand, and an empty hand | The item stays. Later choices ask again |
| A shield or armour, and a new piece for the same body slot | The new piece is not put on. The old one stays |

In the first row the new item is the one in use, and the old one stays marked as worn. That the
player sees the new item in the hand is inferred. The choice cannot put on a marked item that is not
worn. A dead actor gives a marked item up.

No rule for outfit items was found, in the choice or in the equip. So a better weapon most likely
takes the place of an outfit weapon.

## Before and after a fight

An NPC that draws its weapon with nothing in the right hand equips its best weapon first, by the
plain weapon score: no distance and no spells. A general rule orders the draw at every AI update in
a fight. The same choice is made when:

- a weapon that is not a bound one is added to it outside a fight;
- a package with Weapons Unequipped ends, or a fight starts from such a package.

A teammate draws when the player has a weapon drawn within 2,000 units
([drawn weapon](../ai/follower-commands.md#drawn-weapon)).

An item is used only when the weapon is drawn and no equip is waiting. Combat ends when there is no
target and no swing or bow shot is still running. Then the NPC [sheathes](search.md#after-combat).
No step was found that puts a default weapon back: the NPC keeps what it held last.

Outside a fight the torch is checked every 5 s. The NPC takes it out when it is
[dark](#scores), it owns one, and its left hand is free or its weapon is not drawn. It puts it away
when it is light. Indoors, the limit for a light already in the left hand is 120. The light is at most
100, so a held torch always stays out there. After a check that only this higher limit passed, the
next one comes after 25 s. A torch marked "cannot be removed" stays. In a fight, the choice above
decides.
