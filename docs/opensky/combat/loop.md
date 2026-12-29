---
type: Subsystem
title: Combat loop
description: How a fight starts and ends - who is hostile, what makes an actor engage, derived combat state, how many fight at once, the script natives and events, transient caps, combat music, what a save keeps, and the known limits.
tags: [engine, combat, hostility, combat-ai, npc, music, persistence]
---

# Combat loop

The game's rules are on [the Skyrim page](../../skyrim/combat/loop.md).

The combat loop ties the pieces of a fight together: [melee combat](melee.md),
[archery](archery.md), [death and ragdoll](../physics/ragdoll.md),
[actor values](../progression/actor-values.md), [detection](../ai/detection.md),
[navigation](../ai/navigation.md), [package schedules](../ai/package-schedules.md),
[dynamic bodies](../physics/dynamic-bodies.md), and [music](../audio/music.md).

Related pages:

- [Hostility](../ai/hostility.md): how records decide whether one actor attacks another.
- [Combat behavior](behavior.md): the per-actor machine that approaches, attacks,
  blocks, flees, searches, and gives up, and the hit reactions.

## Hostility

Each actor has one hostility value: `neutral` (the start) or `hostile`, meaning it has a quarrel
with the player. It is stored as a world state component, so it is logged, counted, and saved like
every other write ([runtime state](../saves/runtime-state.md)). There is no `dead` value. Death is
its own component, and a second copy of the same fact would have to be kept in step.

The stored value is the session's explicit override: a record of something that already happened.
Two things write it:

1. The player hurt the actor. The melee hit and the projectile impact call the same function, so a
   swing and an arrow anger a target the same way. Calling it twice is safe.
2. A script's `StartCombat`.

Everything else is derived from the records each time it is asked
([hostility](../ai/hostility.md)). With no game data loaded, there is nothing to derive from, and
the stored override alone answers.

## Entering a fight

Hostility is how an actor feels. Starting to fight is a separate step, with three causes:

| Cause | What happens |
| --- | --- |
| The player struck it | It is angered and staggered. It is in the fight for the step it takes to turn around |
| A script called `StartCombat` | It fights at once, without needing to perceive anything |
| It perceived the player | A hostile actor whose detection [state](../ai/detection.md#value-and-state) is detected starts fighting, unhit |

Being suspicious is not enough. A noticed sound is something to investigate, not a target.

## Combat state is derived

"Is the player in combat?" is not stored. It is derived every fixed step from the actors in loaded
cells: the player is in combat when some actor is engaged against the player or the player's allies,
meaning fighting them or searching for them.

This is not the same as "some actor is hostile". An actor that has not noticed the player, and one
that searched, gave up, and went back to work, are both hostile and both out of the fight. Deriving
from engagement is why the combat music stops when the fight ends, not when the actor is killed or
calmed.

An actor whose current AI package has the
[Ignore Combat flag](../../skyrim/combat/groups.md#ignore-combat) is engaged like any other, in the
phase `standingBy`. `CombatLoopRuntime.standBy` lets it notice, lose, and give up its target, and
orders nothing. A reader that asks whether the actor does something for the fight, such as the
package rules or the weapon draw, uses `actsInFight` instead of the phase.

The current target is the nearest hostile living actor, engaged or not, with ties going to the lower
`ReferenceKey`. From the player's side, "who am I fighting?" is answered by turning to face someone.
Nearest, not last hit, because a player who turned to a second attacker has answered by turning.

Deriving keeps it correct. A stored flag would need clearing in each place, and a forgotten one
would leave the player in combat with a corpse.

## How many fight at once

The nearest actors come first. Once 20 fight the player, no other joins
([the rule](../../skyrim/combat/loop.md#how-many-fight-the-player)); one that already fights, or that
has another foe, is never dropped. `openskycli game state packages <ref>` shows a fighter's last move
result as `lastMove`.

## Allies

A summoned or reanimated actor serves its caster ([magic archetypes](../magic/archetypes.md)).
The loop calls such an actor an ally.

- An ally starts calm. The fourth counted blow of the player turns its ally, by [the rules of
  friendly fire](../../skyrim/ai/hostility.md). It then fights the player as any other foe, and
  still serves it. `sidesWithPlayer` tells the two states apart. A raised corpse never turns.
- It joins the [combat group](groups.md) of its caster, and shares its targets.
- With no foe, it walks back to the player and stops 150 units away.
- A blow on an ally uses the same damage formula as a blow on the player. The player's hit reaction,
  the hit trace, and the Block skill use stay with blows on the player.
- An NPC's ally is hostile to the player only when the player's target list holds the ally or its
  caster. Between fights the ally walks after its caster.
- An actor with a leader does not attack everybody under Frenzy.
- An NPC that casts at an ally or a foe aims at that actor, not at the player.

## NPC foes

An NPC fights another NPC by the same rules as the player: who starts, who joins, and who is
dropped is on the [combat groups](groups.md) page. The player is in combat while a group lists it or
while its own list has a target.

## Starting and stopping from a script

`StartCombat`, `StopCombat`, and `StopCombatAlarm` are `Actor` natives ([Papyrus actor
natives](../scripting/papyrus-actor-natives.md)). They go through the combat loop, so a script's
fight enters by the same door as any other.

## Script events

The melee, projectile, and combat loop paths all report hits the same way. A hit event carries
exactly the seven `OnHit` parameters the Creation Kit documents. Each path reports after the damage
is applied, so a handler that reads the target's health sees the blow. The player's swing sets
`abPowerAttack`, `abSneakAttack`, and `abBashAttack` for a power attack, a sneak attack, and a bash,
and an arrow sets `abSneakAttack`. An NPC's blow sets `abPowerAttack` for a power attack and
`abHitBlocked` for a blocked one, but not `abSneakAttack` or `abBashAttack`. The `akSource`
and `akProjectile` handles name base records with no script instance: a handler can compare and log
them, but cannot call a method on them.

Deaths come from the death latch in the ragdoll runtime.

The condition side reads the same state ([conditions](../scripting/condition-records.md)).
`GetCombatState` is 1 for an actor in a group and 2 while that group searches. The combat target
of an actor is the one it chose from its group's list.

## Transient caps

Four groups grow during a fight and none shrinks by itself. Without limits, a long session in one
room ends with a thousand of each.

| Group | Limit | Trim order | What a trim costs |
| --- | --- | --- | --- |
| Arrows in flight | 12 | Oldest first | Recorded as `.cancelled` in the trace |
| Arrows stuck in the world | 15 | Oldest first | Pulled back out |
| Corpses simulating | 8 | Oldest first | Stops stepping, keeps its resting pose |
| Dynamic bodies awake | 64 | Ascending `ReferenceKey` | Sleeps where it is |

The other numbers are OpenSky's. Each was
picked from what the engine can carry at frame rate. Dynamic bodies are placed by the cell build and
have no spawn time, so they sleep in key order. Nothing is deleted from view: the cap costs motion,
not position.

## Combat music

The [strength rule](../../skyrim/combat/strength.md) decides about once a second whether battle
music plays. It reads each fighter's strength and group, so a fight between two NPCs can play it
too.

When the rule turns the music on, the [music](../audio/music.md) director adds the battle music to
its list, and removes it when the rule turns it off. `openskycli game state music` shows the last
decision.

## What a save keeps

Hostility goes in `CBTS` and faction memberships in `FCTN` ([actor
chunks](../formats/save-actor-chunks.md)). `CBTS` holds only the explicit override, never the
derived answer. Saving a derived answer would freeze a decision the next load should make again: a
plugin that changes a faction relation must change who is angry. An unknown hostility byte loads as
neutral.

Before a save, and after a load, the loop drops what a reload cannot rebuild: arrows in the air,
falling corpses, attack phases, and the damage flash. What stays is what a component holds:
hostility, actor values, and death. A fight saved mid-swing loads as a fight, without the swing.

## Fall damage

The walk controller keeps the highest point of a fall and reports the drop when the actor lands.
A drop above `fJumpFallHeightMin` hurts: damage is
`(height - fJumpFallHeightMin) * fJumpFallHeightMult` raised to `fJumpFallHeightExponent`. The
player and NPCs use separate settings (`fJumpFallHeight*` and `fJumpFallHeight*NPC`). A landing
slower than `fJumpFallVelocityMin` does no damage. The perk entry point `Mod Falling Damage`
scales it, and so does the [difficulty](../../skyrim/combat/difficulty.md) multiplier of the actor
that fell, at most 1.
The formula follows the setting names; no open source gives it. `openskycli game state player`
shows the last fall under `lastFall`, with the name of the player's hard-landing sound
([footstep sounds](../../skyrim/audio/footstep-sounds.md#the-hard-landing)).

## Limits

- An NPC swings the first weapon it has equipped, with its `WEAP` damage and reach and its
  tempering, as the player's weapon is read. With none it swings unarmed. An NPC with a bow shoots
  ([archery](archery.md#npc-archers)).
- A combat event aimed at an NPC, such as a stagger from the player's swing, goes to that NPC's
  behaviour graph ([actor graphs](../animation/actor-graphs.md)). An NPC that runs no graph, or
  whose graph lacks the event, answers false, and the trace says it did not play. The combat loop's
  own reactions are single clips ([actor animation](../animation/actor-animation.md)).
