---
type: Subsystem
title: Pickpocketing
description: Where OpenSky reads a pickpocket rule from its own data or its own reading.
tags: [inventory, crime, skills]
---

# Pickpocketing

The game's rules are on [the Skyrim page](../../skyrim/crime/pickpocket.md).

## Stats

The split of the two stats is OpenSky's reading of the wiki: "Items Pickpocketed" goes up by one for
each success, and "Pockets Picked" at the first success after the pockets open.

## A failure

`CrimeReporter.reportPickpocket` asks these questions in order:

1. Is the player in jail, in a faction with an escape price? Then `escapeByPickpocket` runs the
   escape, and there is no pickpocket crime.
2. Does the target let it go? `CrimeOwnershipWorld.letsPickpocketGo` reads the cell the target
   stands in and the target's factions. The target says `PICN`, and nothing is recorded.
3. Otherwise the crime is recorded with the target as the first witness and every other actor that
   detects the player after it. The target says `PICC`.

The "already warns" check of the game never passes there, so OpenSky does not have it.

A target that is not a guard starts to fight in the same step. `CrimeAlarmState.angry` keeps its
anger, and the hostility of the fight comes from `CrimeAlarmState.fighters`. The anger ends when
the player owes nothing more, or when a script calls `StopCombat` or `StopCombatAlarm`. A crime
that cost no gold is kept in `unpaidAngry`, because otherwise the empty ledger would end the fight
at once.

A guard takes the crime only when `CrimeSessionWorld.canTakeCrime` says it is free.

## The refusal

The day of the catch is a script-state value on the target, so a save keeps it. Beside it the
target keeps the crime faction the catch was charged to.

OpenSky forgets the catch for a calm effect delivered from self with an area, on any
actor but the caster.
