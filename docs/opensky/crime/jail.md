---
type: Subsystem
title: Jail
description: How OpenSky runs a jail sentence - the fallback, the quest items, skill loss, and what a save
  keeps.
tags: [engine, crime, factions]
---

# Jail

The game's rules are on [the Skyrim page](../../skyrim/crime/jail.md).

## Going in

A faction with no `JAIL` door, or a door that cannot be entered, falls back to serving the
sentence at once: the clock moves forward and the player stands on the marker. A marker outside
the loaded cells loads its area behind a loading screen, as `MoveTo` does. That works for a
`Skyrim.esm` marker only. A marker from another plugin, such as a `Dragonborn.esm` one, is still
reached only when it is loaded.

OpenSky reads both parameters. `abRemoveInventory` false leaves every item on the player, and the
jail outfit is still worn. A quest item never goes to the chest, because a quest item cannot leave
the inventory ("Quest Items cannot be removed from your Inventory.", `sDropQuestItemWarning`). In a
real jail the inventory menu does not list the quest items until the stay ends. Outside a real jail
they are listed. Whether the stay is real is saved with it.

The stay begins in the first cell the player stands in after the arrest. That is the jail cell.

The jail clothes are given and put on piece by piece. They do not become the player's outfit, so a
second stay gives them again.

## Skill loss

No source gives the exact rule. OpenSky clears the progress of `ceil(18 x days / maximum days)`
skills: 3 for one day, 18 for seven. It picks the skills nearest their next level first, so the
loss is felt. Both the count and the order are OpenSky's reading.

## Saving

A save keeps the stay on the player's script state
([SCRS](../formats/save-world-chunks.md#scrs-script-state)): the faction, the gold, the
days, the marker, the chest, and the outfit. The cell of the arrest is not kept. After a load the
cell the player stands in counts as the jail cell.

## Commands

- `openskycli pex-calls SendPlayerToJail` lists the calls in the vanilla scripts.
