---
type: Game Behaviour
title: Jail
description: How a jail sentence runs in the game - the cell, the belongings chest, the jail outfit, serving
  the time, skill loss, and escape.
tags: [engine, crime, factions]
---

# Jail

A guard's arrest can end in jail ([guards and arrest](guard-response.md)). This page
covers what happens from the jail door to release or escape.

Sources: the Creation Kit wiki pages "Creating a Custom Crime Faction",
"SendPlayerToJail - Faction", "ServeTime - Game", "Escape Jail", and "OnStoryServedTime - Quest",
and UESP "Skyrim:Crime", Going to Jail.

## The faction's jail links

A crime faction names its jail in five `FACT` fields ([factions](../formats/factions.md)):

| Field | Creation Kit name | Use |
| --- | --- | --- |
| `JAIL` | Exterior Jail Marker | A PrisonMarker door outside the jail. Its `XTEL` leads to the PrisonMarker inside the cell |
| `WAIT` | Follower Wait Marker | Where followers wait |
| `STOL` | Stolen Goods Container | The evidence chest for stolen goods |
| `PLCN` | Player Inventory Container | The chest for the player's other belongings |
| `JOUT` | Jail Outfit | What the player wears in the cell. Vanilla factions use `BeggarOutfit` |

The tutorial: the two PrisonMarkers "must link to eachother in their teleport data". The outside
one is "where the player ends up after paying the fine or being released from jail".

## Going in

`SendPlayerToJail` runs these steps:

1. Stolen goods go to the `STOL` chest, as for a paid fine.
2. The bounty is cleared, so guards in the jail do not arrest the player again.
3. The player goes through the `JAIL` door, so they arrive at the PrisonMarker in the cell.
4. Everything else the player carries goes to the `PLCN` chest, except one lockpick. UESP: "You
   are able to keep one lockpick, which you can use to try to escape".
5. The `JOUT` pieces are given and worn.

### The two parameters in the game

`Faction.SendPlayerToJail(bool abRemoveInventory = True, bool abRealJail = True)` takes two
switches. The Creation Kit wiki (<https://ck.uesp.net/wiki/SendPlayerToJail_-_Faction>) says:

- `abRemoveInventory`: whether everything is taken from the player.
- `abRealJail`: whether the player goes to "real" jail.
- Quest items are only hidden when the player goes to real jail.

| `abRemoveInventory` | `abRealJail` | Inventory | Quest items |
| --- | --- | --- | --- |
| true | true | Taken | Hidden |
| true | false | Taken | Not hidden |
| false | true | Kept | Hidden |
| false | false | Kept | Not hidden |

The vanilla scripts call it 8 times. Seven pass both
`true`. One dialogue fragment, `TIF__00020F99`, passes `false, true`, so it jails the player
without taking their things.

## Serving the sentence

UESP: "To serve your sentence, sleep in a cell bed. You'll awaken when your time has been served."
Activating any bed during a stay asks `sServeSentenceQuestion`, "Do you want to serve your time in
jail?", with the buttons `sYesText` and `sNoText`. UESP "Skyrim:Blindsighted" quotes the question as
"Serve your time in jail?". Yes serves the sentence; `Game.ServeTime` serves it without asking.
Serving:

- moves the game clock forward by the sentence;
- clears skill progress (below);
- takes the `JOUT` pieces back and returns everything in the `PLCN` chest;
- sends the player out through the PrisonMarker in the cell, to the `JAIL` marker;
- adds the days to "Days Jailed", and fires `STIJ` (served time) with the faction, the bounty, and
  the days.

"Times Jailed" counts at the arrest, and the `JAIL` story event fires there.

## Skill loss

Serving clears progress before the time of the sentence passes. The bounty decides, not the days:

1. N = the bounty with the jail's faction, violent and non-violent, × `fCrimeGoldSkillPenaltyMult`
   (0.1), rounded down.
2. N times, the skill with the lowest progress above 0 toward its next level loses all of that
   progress. It stops early when no skill has progress left.

Skill levels never drop, and nothing is random. Example: a bounty of 40 clears the 4 skills with the
least progress. A bounty of 180 clears all 18.

UESP describes the result by days: "the longer your sentence, the more skills are affected". A larger
bounty gives a longer sentence, so both agree in direction.

## Escape

Leaving the jail cell by any way but serving is an escape. UESP: "If you do escape, your bounty
will remain." So the bounty cleared at the arrest is owed again, in its violent and non-violent
halves. The escape adds the faction's escape price (`CRVA` escape, or
`iCrimeGoldEscape` 100) to the violent half, because the Creation Kit's Crime page lists escape
under "Major Crimes", and the ledger counts it. The escape
fires `ESJA` with the player as `R1` and the faction as `F1`, and counts "Jail Escapes". The
belongings stay in the `PLCN` chest for the player to find.

The escape is only a price on the bounty. The game makes no crime for it, so no witness reports it,
no guard takes it, and [`ARRT`](../quests/story-manager.md#the-arrest-event) never names it.

## Followers

At the arrest, the game moves each follower that is with the player: an actor whose package
targets the player, that is not waiting, alive, and enabled.

- The follower goes to the faction's `JAIL` marker. That marker is a door, and the follower stands
  at the door itself. The player goes through the door into the cell.
- The follower's package is set to wait. It is not dismissed.
- When the sentence is served, each waiting follower within 40000 units of the `JAIL` marker
  follows the player again.
- An escape releases the waiting followers within 40000 units of the marker in the same way.

The faction's `WAIT` marker field is not used for this.
