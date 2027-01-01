---
type: Game Behaviour
title: Theft
description: How the game finds the victim of a theft, and which faction gets the gold.
tags: [game, crime, factions, theft]
---

# Theft

A theft has a victim, and the victim's crime faction starts the choice of the faction that gets the
gold. The faction of the place, or hold, is never charged for a theft.

## The victim

The game looks for the victim in this order:

1. Among the actors with full AI processing: the first living owner, or member of the owning
   faction, that does not ignore the crime. This step counts only when the sum below is above 0.
2. When the owner is a unique NPC, that NPC, wherever it is.
3. When the owner is a faction, the first unique `NPC_` record, in form order, that belongs to the
   faction and has an actor in the world. That actor can be far away.

The sum of step 1 is:

- the highest level at which any actor in range detects the player, from results of at most 2
  seconds old, and -1000 when there is none;
- plus the weight of one piece taken from the world. A container always adds -1, and a horse adds
  the weight in its `NPC_` record.

An arrow outside Survival Mode
[weighs -1](../items/inventory-equipment.md#items-with-no-weight). The weight never adds a witness:
a theft is reported only when the victim or another witness detects the thief without it.

## The faction that is charged

```mermaid
flowchart TD
    A{Is there a victim?} -- no --> N[Nobody is charged:<br/>no gold, no alarm, no witnesses]
    A -- yes --> B{Has it a crime faction?}
    B -- yes --> C[Start with the victim's faction,<br/>then ask the witnesses]
    C --> D{Does the victim or a<br/>caring witness detect the thief?}
    D -- yes --> G[Gold]
    D -- no --> U[No gold, the crime is not known]
    B -- no --> E{Does the victim<br/>detect the thief?}
    E -- no --> U
    E -- yes --> F{Has the victim's own<br/>placed reference an owner?}
    F -- no --> U2[Nobody is charged, no gold]
    F -- yes --> H[The owner's crime faction gets the gold]
```

**The witnesses.** A witness can change the faction when all of these hold:

- it has a crime faction, and that is not the present one;
- the steal multiplier of that faction is above 0;
- it cares about the present faction: it is the same faction, or it is in the witness's shared crime
  list;
- it detects the player.

The witnesses are asked in the order of the list. A guard that fits moves the crime to the guard's
faction at once, and a later guard of another faction can move it again. A witness that is not a
guard counts only when no guard came before it. The search then stops, so a guard later in the list
is not asked.

All High actors that can be a witness join the list of a theft without a detection test. The victim
joins when it detects the thief. An actor that does not detect the thief leaves the list at its next
update.

**The owner of the victim.** When the victim has no crime faction, the game reads the owner on the
victim's own placed reference (`XOWN`). A faction owner gives the crime faction of a loaded member
of that faction. An NPC owner gives the crime faction of its actor, else of its record. A person
normally has no such owner, so nobody is charged.

Example: the player takes a cup from a house in Whiterun, and its owner has no crime faction. The
owner sees it. No bounty is added, although a Whiterun guard stands next to the owner.

## Stolen, but not known

The value of the item is added to the "stolen, no crime known" total of the location's faction when
there is no victim, and also when nobody who matters detected the theft. The faction is the `FNAM`
of the location, else of the nearest parent location that has one. The Papyrus function
`Faction.GetStolenItemValueNoCrime` reads this total.
