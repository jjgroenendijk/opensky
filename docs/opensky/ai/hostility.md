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
| 3 | Relationship and factions | The rank (script-set, else `RELA`), merged with the `FACT` relations |
| 4 | Default | Neutral |

Row 3 merges [as the game does](../../skyrim/ai/hostility.md#how-the-game-combines-rank-and-factions).
The rest of the order is OpenSky's:

- The override is first because it records something that happened this session. An actor the
  player stabbed does not calm down because the records say they are friends.
- Crime is next, because a bounty is also something the player did.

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

OpenSky keeps each ordered pair's reaction. A loaded actor is always at the High level, so an answer
is kept for every loaded pair, and given only while both actors are loaded. These clear it:

- A membership write, seeding included: every pair of that actor.
- `SetRelationshipRank`: the first actor's record about the second.
- `SetAlly` and `SetEnemy`: every pair. `SetPlayerEnemy`: every pair of the player. `SetReaction`:
  nothing.
- A change of the player's crime state, or of an actor's stored hostility: every pair of the player.
  When an alarm is about an NPC, every pair of that NPC too.
- The player's Disguise starts or ends: every pair of the player. `MagicCoordinator.playerDisguise`
  holds the actor of the newest effect, and only the end of that effect counts.
  `FactionCoordinator.disguisePlayer` keeps it for the pairs about the player.
- A cell detaches: every pair whose observer left with it (`dropAbsentObservers`).
- A new game or a load: every pair.

A full reset of an actor that is not loaded clears no record about it.

After `SetRelationshipRank` the first actor's detection pass runs in the next perception step. After
a full reset of one actor, the pass of that actor does, and of each one that had a stored reaction to
it ([detection schedule](detection-schedule.md#limits-and-repeatability)).

The stored hostility of an actor is read at each question, over the kept reaction.

## Followers

`FollowerHostility` holds the game's
[rules for teammates and commanded actors](../../skyrim/ai/hostility.md#teammates-and-commanded-actors).
The faction coordinator and the condition functions both ask it before they read the reaction. It
reads who leads an actor, and the target list of an adult, at each question, so nothing of it is
kept with the pair. `Actor.GetFactionReaction` still answers about the follower itself. While the
commander of an actor is not loaded, the actor counts as one without a leader.
