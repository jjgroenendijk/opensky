---
type: Subsystem
title: Combat groups
description: How OpenSky keeps the combat groups of NPCs and of the player, their shared records, and the witnesses of an attack or a killing.
tags: [engine, combat, combat-ai, npc, detection]
---

# Combat groups

The game's rules are on [the Skyrim page](../../skyrim/combat/groups.md).

## The book

`CombatGroupBook` is a value that holds every group: its members, its shared target list, and
whether it searches. An actor is in one group at most. `CombatLoopRuntime.GroupSteps` is the only
code that changes the book, so each way into a fight asks the same question: does every member
accept the new target? The rules are pure values:

| Type | Question |
| --- | --- |
| `CombatAcceptRule` | Does one actor accept one target? |
| `CombatDropRule` | Does the group give a target up at this check? |
| `CombatTargetChoice` | Which listed target does one member fight? |

Each fixed step runs in this order: detection passes, fights that start on sight or by help, the
witnesses, the player's group, the target checks, the [searches](search.md), the threat ratios, and
then each fighter's own behaviour.

## The records

Perception keeps what a group knows of a target, because the checks of all members feed it. The
combat loop gives perception the groups (`perceptionGroups`) and reads the answer back through the
`CombatGroupWorld` port. A merge and a split carry the records over, so no group starts blind.

The player is an observer in the detection pass like any NPC. So "the player detects this actor" has
one answer for the player's own group, the battle music, and the condition functions.

## Whom a blow may harm

`combatTargets(of:)` is the target list of the attacker's group. The rules that ask whom an actor
fights, such as a friendly blow or a spell area, read that list.

## Witnesses

A blow and a killing by the player each make an event with the actors that could see it. An event
waits for each witness until perception has checked both sides, and the witness then judges it once.
The rule is `CombatWitnessFacts.turnsOnAttacker`
([the game's](../../skyrim/crime/violent-crimes.md#a-witness-to-an-attack)). Events that wait
are not saved.

## State read

`openskycli game state social` lists the groups under `combatGroups`, and the record of each target
under `detection`.
`openskycli game state music` shows the strengths and the threat ratio.
