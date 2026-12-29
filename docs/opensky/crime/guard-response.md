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

- Farther than 180 units (the use-key reach), the guard's package is paused and it walks to the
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

## Seeking the arrest

`GuardResponseState` holds two times for each crime faction. `enemySince` is a game time, and the
faction is an enemy of the player for 24 hours after it. `soughtSince` is a time of play: while it is
set, the guards of the faction attack at once and do not confront. Every tick `CrimeCoordinator`
ends the states whose [time is over](../../skyrim/crime/violent-crimes.md#when-guards-seek-the-arrest).
Play time comes from `advanceReports(by:)`, which does not run while the game is paused.

The [yield](../combat/yield.md) reaches the crime side through `CrimePort`: `surrender(to:)`,
`resumeResistance()`, and `forgiveCrimes(against:)`. `Actor.StopCombatAlarm` on the player calls
`markBeingArrested()`. `openskycli game state alarm` shows all of it under `arrest`.

## NPC criminals

An [NPC criminal that a guard answers](../../skyrim/crime/reports.md#npc-criminals) flees through
`PackagePort.startFlight`. The package coordinator holds the actor out of package selection and
runs an `ActorFlight` for it, with the rules for a
[flight outside a fight](../../skyrim/combat/fleeing.md#outside-a-fight). The way out comes from a
navmesh search with no fixed goal: `NavigationFlight` gives each step its cost, and the search ends
on the first triangle far enough from every threat. The flight ends when the actor joins a fight,
falls, or unloads. The `IsFleeing` condition reads it.

`Actor.SetAttackActorOnSight` leaves a mark on its actor (`ScriptedStateName.attackedOnSight`).
`HostilityDerivation` reads it, so an actor that would only be wary of the marked one attacks.
`FactionCoordinator` applies the mark outside its cache of pairs, so a script's change counts at
once.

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
