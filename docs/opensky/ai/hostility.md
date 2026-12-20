---
type: Subsystem
title: Hostility
description: How one actor's regard for another is derived from the session override, crime, relationships,
  and faction relations.
tags: [engine, combat, hostility, factions, relationships, npc]
---

# Hostility

The game's rules are on [the Skyrim page](../../skyrim/ai/hostility.md).

The [combat loop](../combat/loop.md) asks it about the player.

## Order of the terms

Asked what `observer` makes of `target`, the derivation takes the first term that answers:

| Order | Term | Source of the answer |
| --- | --- | --- |
| 1 | Session override | The stored hostility: `StartCombat` or the player's blow |
| 2 | Crime | Guards and a bounty ([guard response](../crime/guard-response.md)) |
| 3 | Relationship | A rank a script set, else the `RELA` rank between the two `NPC_` bases |
| 4 | Faction | The `FACT` relations between the two actors' memberships |
| 5 | Default | Neutral |

Only row 3's place comes from a source. The rest of the order is OpenSky's:

- The override is first because it records something that happened this session. An actor the
  player stabbed does not calm down because the records say they are friends.
- Crime is next, because a bounty is also something the player did.
- Faction comes before the default.

A raw value outside either named range gives no reaction, not a guessed one, and the relation index
counts the `XNAM` entries it dropped. The vanilla install has none.

Confidence is decoded but not used here. "Cowardly actors NEVER engage in combat" is about engaging,
and hostility records regard.

## Memberships at runtime

The derivation reads the runtime faction membership component
([factions](factions.md#runtime-membership)), not the `NPC_` record. So an actor a quest
added to the Companions stays in after a reload, and an actor the player was never near costs
nothing until something asks.

The player's memberships are seeded from the `Player` actor record (`Skyrim.esm` `000007`). That
record lists `PlayerFaction`, which many `FACT` relations name. For example,
`RiftenRatwayFactionEnemy` is an enemy of `PlayerFaction`, so an Aggressive member attacks the
player on sight.

A new game and a loaded save replace the stored memberships. An actor is then seeded again the
first time something asks, as after a restart of the app.

Seeding walks the actor's template chain once per actor per session.

OpenSky keeps each ordered pair's answer too. An answer is
given only while both actors are loaded, as before.
