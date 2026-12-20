---
type: Subsystem
title: Guards and arrest
description: How OpenSky makes guards confront or attack the player, ends an arrest, and serves the crime
  natives.
tags: [engine, crime, factions, combat, papyrus]
---

# Guards and arrest

The game's rules are on [the Skyrim page](../../skyrim/crime/guard-response.md).

## Arrest or attack

The non-violent line is 0 in vanilla. OpenSky reads 0 as "no line": a theft bounty alone never
makes guards fight. This is OpenSky's reading. Reading 0 as "any bounty" would make every guard
fight over one stolen spoon, which the game does not do.

## Hostility

Guard hostility is refreshed from the ledger every tick.

## Confrontation

At most one guard confronts the player at a time: the nearest guard that perception has at
"detected", whose faction the player owes, and that would confront rather than fight.

- Farther than 192 units (the use-key reach), the guard's package is paused and it walks to the
  player. It finds a new path only after the player moves half that distance from where it was
  sent.
- Within reach, the session opens the load order's own guard dialogue. The dialogue's script
  fragments reach the ending through `PlayerPayCrimeGold` and `SendPlayerToJail`.

A conversation that could not open holds that guard back for one game hour.

A conversation that closes with the bounty cleared, but not through `PlayerPayCrimeGold` or
`SendPlayerToJail`, sent the guard away quietly: a bribe, a Thane's status, or the Thieves Guild.
It ends the [pickpocket](pickpocket.md) refusals charged to that faction.

This state lives in the session, not in a saved component, like the set of assaulted actors. A
loaded save starts every encounter again from the ledger.

## Paying and jail

The evidence chest is usually not loaded during an arrest. A loaded chest is written through its
placement. A chest that is not loaded is written under its reference key with no plugin starting
contents, so a chest first touched this way stops reading its `CNTO` list. On vanilla data this is
harmless: every `STOL` in `Skyrim.esm` places `EvidenceChestStolenGoods` or
`EvidenceChestPlayerInventory`, and neither has a `CNTO`. A faction with no `STOL` leaves the goods
with the player, because taking goods does not mean deleting them.

## Condition functions

These cases report "unavailable" instead of 0: no `FACT` data, a parameter naming a faction
no plugin defines, and a null parameter for an actor with no crime faction outside any hold
([condition evaluation](../scripting/conditions.md)).

## Papyrus natives

`Faction.SendAssaultAlarm` picks the resident member nearest the player, and charges the assault as
`Actor.SendAssaultAlarm` does. With no resident member nothing happens.

A refused payment, or a sentence with no bounty, fails with a reason, so the script log says why
nothing happened.

The three alarms count as seen, without asking perception. Asking detection would let a scripted
alarm fail silently because the witness faced away. Nothing warns first before a trespass alarm.
