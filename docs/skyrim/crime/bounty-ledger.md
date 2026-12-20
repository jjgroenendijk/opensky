---
type: Game Behaviour
title: Bounty ledger and stolen goods
description: How bounties and crime counts are kept per crime faction, the violent and non-violent halves, and how the stolen mark follows goods.
tags: [engine, crime, factions, inventory, runtime-state, save]
---

# Bounty ledger and stolen goods

This page covers what a [crime](bounty.md) leaves behind: gold owed, a count, and stolen
goods.

## The bounty ledger

A criminal has one row per crime faction: the gold owed and the seven crime counts.

A bounty is kept per crime faction, not per hold.
The twelve separate bounties UESP names (nine holds, the Companions, the Orc strongholds, and
Raven Rock) are twelve crime factions. `Faction.GetCrimeGold` also asks per faction.

Counts are kept beside gold because they cannot be derived from it: an unseen crime moves one and
not the other.

Changing or setting the gold leaves the counts alone. Paying a fine settles the debt, it does not
undo the crime. Gold never goes below zero.

### Violent and non-violent gold

Each row keeps its gold in two halves, because the Creation Kit asks for them separately: two
condition functions and two `Faction` natives each read one half, and `ModCrimeGold` has an
`abViolent` flag. The Creation Kit wiki's [Crime](https://ck.uesp.net/wiki/Crime) page lists
trespassing, pickpocketing, and theft under "Minor Crimes", and assault, murder, and escape under
"Major Crimes". The major ones are the violent half. The page was read through the Wayback
Machine (environment).

The total still answers "how much is owed", because `GetCrimeGold` and a guard's fine both mean
the total. `SetCrimeGold` is documented as setting "the amount of non-violent crime gold", so
changes default to the non-violent half. Paying or serving time clears both halves.

## Stolen goods

UESP: "Stolen items in your inventory will be marked with the word 'Stolen', even if you were
able to steal the item without being detected. As long as this tag is present, the item is
considered stolen."

So the mark follows the goods, not the bounty. It is part of the stack key, not a property of the
item: "Should you steal multiple items of the same type, each item considered stolen is tracked
separately when dropped." Ten honest arrows and one stolen arrow are two stacks of one base, honest
first.

- The plain count still gives the total of both, because that is what every older question means.
- Removing items uses honest copies first. So a player with both gives up the ones with no
  consequence.
- A transfer carries the split to the other side.
- Taking from an owned container marks the goods already moved as stolen.

A trade carries each side's split. Selling stolen goods gives the merchant stolen goods, and the
gold that comes back is honest ([vendor factions](../items/vendor-factions.md)).
