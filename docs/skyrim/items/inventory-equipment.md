---
type: Game Behaviour
title: Inventory and equipment
description: What an NPC wears, which hands an item fills, how ownership is meant, and carry weight.
tags: [engine, inventory, equipment, app-ui]
---

# Inventory and equipment

A null `XOWN` means no owner. It does not mean "owned by form 0".

## What an NPC wears

One routine decides what an NPC wears. It takes off what the NPC wears, except items a script
locked on, then puts on the items of its current outfit. It adds an outfit item the NPC no longer
holds. Then two picks follow:

- Armour, for a teammate only: for each body slot, low bit first, the held armour with the
  highest armour rating for that actor, its temper, skill, and perks included. Clothing scores 0.
  The score starts below any rating, and only a strictly higher one wins. On a tie the item held
  in the larger count wins, then the first one found. A later slot's pick can take off an earlier
  one it overlaps. Enchantment and value do not count.
- A weapon, for every NPC: the score is the weapon's damage for that actor, times its speed, times
  1.0 for melee or 0.2 for a bow or crossbow, times the combat style's melee or ranged weight. A
  weapon only the player may use, or one the race cannot use, is skipped. The score starts at 0,
  and only a strictly higher one wins; on a tie the larger count wins. Of two two-handed kinds the
  higher one stays. One weapon is worn, and a bow or crossbow also takes the first matching
  ammunition found. A dead or dying NPC, or one whose package puts weapons away or sleeps in a
  bed, skips this step.

The routine runs when the NPC's 3D is built fresh with nothing worn, such as after a cell change or
a load. It runs when armour or a weapon that is not bound moves between the player and a teammate,
either way. It also runs on a reset or respawn, when a script changes the outfit, and when a worn
item is removed. It has no timer, and the start of combat does not run it. So an NPC that is not a
teammate never wears armour it is given, and a dismissed follower goes back to its outfit at its
next run. This comes from a clean-room read of `SkyrimSE.exe` on 2026-11-24.

## Hand occupancy

Which hands a weapon fills does not come from a bit field on the item. It comes from the `WEAP`
`ETYP` link, resolved through the `EQUP` records of the same plugin
([shout records](../formats/shouts-equip-slots.md)):

| Slot | Hands |
| --- | --- |
| `EitherHand` | right, or left when equipped into the left hand |
| `BothHands` | both |
| `Shield` | left |
| A slot that names no hand, like `Voice` or `Potion` | none |

A shield is the one armour piece with an `ETYP`: it names `Shield`, so it fills the left hand.
That makes a shield and a two-handed weapon conflict, and equipping one unequips the other, as in
the game. Other vanilla armour has no `ETYP` and fills no hand.

Ammunition (`AMMO`) fills neither a hand nor a body slot. It has a slot of its own, so equipping
one kind of arrow unequips the other, and it never conflicts with a weapon or armour.

In vanilla, 5 weapons have no `ETYP` at all, and every other one resolves.

A spell's `ETYP` needs one difference a weapon's never did. `BothHands` and `EitherHand` name the
same two parents. They differ only in the "use all parents" byte of `DATA`, because the player
chooses the hand for a spell.

## Carry weight

The player is over-encumbered when the carried weight is above the `CarryWeight` actor value ([UESP
Carry Weight](https://en.uesp.net/wiki/Skyrim:Carry_Weight)). Worn armour counts at its perk weight
([perk entry points](../progression/perk-entry-points.md#armour-weight)). An over-encumbered player
can only walk: run and sprint fall back to walking. The HUD shows `sOverEncumbered` once, when the
state starts. Fast travel is refused too ([world map](../ui/world-map.md)).
