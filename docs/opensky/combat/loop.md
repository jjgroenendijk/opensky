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

An actor whose current AI package has the Ignore Combat flag is never engaged, and leaves a fight it
was in.

The current target is the nearest hostile living actor, engaged or not, with ties going to the lower
`ReferenceKey`. From the player's side, "who am I fighting?" is answered by turning to face someone.
Nearest, not last hit, because a player who turned to a second attacker has answered by turning.

Deriving keeps it correct. A stored flag would need clearing in each place, and a forgotten one
would leave the player in combat with a corpse.

## How many fight at once

At most eight actors are engaged, the same as the most simultaneous movers. Every engaged actor asks
the mover for a path, so a ninth would be a fighter whose approach never starts. A silent cut would
read as "nobody else was fighting".

Actors that are not fighting walk with the same movers, for example a sandbox package. When all
eight slots are taken, a fighter's move stops the walker that is not fighting and stands farthest
from the fighter, and takes its slot. That walker's package asks again later. A fighter never takes
another fighter's slot. `openskycli game state packages <ref>` shows a fighter's last move
result as `lastMove`.

## Allies

A summoned or reanimated actor serves its caster ([magic archetypes](../magic/archetypes.md)).
The loop calls such an actor an ally.

- An ally starts calm. The fourth counted blow of the player turns its ally, by [the rules of
  friendly fire](../../skyrim/ai/hostility.md). It then fights the player as any other foe, and
  still serves it. `sidesWithPlayer` tells the two states apart. A raised corpse never turns.
- It fights the foe nearest to it among the actors that fight the player within 2048 units of the
  player. It engages without having to see the foe.
- With no foe, it walks back when it is more than 300 units from the player, and stops 150 units
  away. These three distances are OpenSky values; no record names them.
- A foe fights the nearest of the player and the player's allies that it has detected. A foe that a
  script sent at the player with `StartCombat` keeps the player.
- A blow on an ally uses the same damage formula as a blow on the player. The player's hit reaction,
  the hit trace, and the Block skill use stay with blows on the player.
- An NPC's ally is hostile to the player only when the player's target list holds the ally or its
  caster. `playerTargets` is that list: each actor that fights the player and that the player has
  noticed. Between fights the ally walks after its caster.
- An actor with a leader does not attack everybody under Frenzy.
- An NPC that casts at an ally or a foe aims at that actor, not at the player.
- Allies take what is left of the engagement cap after the foes.

## NPC foes

An NPC fights another NPC as well as the player. The rule is the game's [hostility
test](../../skyrim/ai/hostility.md#aggression-draws-the-weapon): an actor attacks on sight the
actors its aggression and reaction make it hostile to, and it is hostile to a target that fights it,
unless it counts that target an Ally or a Friend.

- Each living NPC finds the NPCs within 4096 units that it is hostile to on its own detection
  pass. After each pass the next comes a random 1 to 2
  seconds later. A combat target is picked again at once when it is no longer valid, else 1 second
  after the last pick, or 3 seconds after a pick that changed it. The player's allies are left
  out; they keep the rules above.
- Perception tracks each such pair. When the observer detects its foe, it fights it.
- An actor that an NPC fights, fights back. It engages without having to see the attacker.
- A calm actor that helps an ally fighting an NPC fights that NPC too, through Assistance
  ([Confidence and Assistance](behavior.md#confidence-and-assistance)).
- An actor that fights the player picks the nearest of the player, the player's allies it has seen,
  and its NPC foe. While it has a foe, a player it has not detected does not pull it away.
- The player is a target only when it is on the actor's [target
  list](../../skyrim/combat/loop.md#who-is-on-the-target-list). `playerListers` holds the actors
  that list the player: by detection, a blow, a joined fight, or a direct start of combat, until
  the fight ends. A fight ends when no target is left.
- The player is in combat only while an actor fights the player or the player's allies.
- `settleFrenzy` ends an actor's fight as its Frenzy starts and as it ends, by [the game's
  rule](../../skyrim/magic/archetypes.md#influence). At the end, an attacker of that actor with no
  other foe leaves combat too.
- `openskycli game state actors` shows each actor's combat `target`.

The range is an OpenSky value.

## Who an assisting actor fights

In OpenSky, the checks on the Skyrim page run in this order for each calm actor within 2,048 units
of an ally in a fight. Perception tracks each such pair, so the helper asks only once it detects the
ally. The follower is the actor a script made the player's teammate, and the owner is the actor that
commands a summon. The 300 seconds of resisting arrest are counted in game seconds. Every target
counts as having AI. A helper of an ally fighting an NPC takes that NPC as its foe, unless it would
help that NPC too.

## Starting and stopping from a script

`StartCombat(Actor akTarget)` and `StopCombat()` are `Actor` natives ([Papyrus actor
natives](../scripting/papyrus-actor-natives.md)). Both go through the combat loop, not straight to
the component, so a script's fight enters by the same door as the player's.

- `StartCombat` engages the actor at once and records the target.
- Only the player is accepted as the target. Naming anyone else is a counted failure that says why.
- `StopCombat` ends the fight and leaves the stored hostility alone. The wiki's `StopCombat` stops
  the fighting. Changing how someone feels is a different function.

So an actor stopped mid-fight is still hostile and still in front of the player, and the next step
starts the fight again. A vanilla script that means it also calls `SetRelationshipRank`. The two are
separate calls.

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
`GetCombatState` reads the behavior phase, not stored hostility: 0 for an actor that hates the
player but has not noticed them, 1 while fighting, and 2 while searching. Run-on type 3 (combat
target) resolves as above: the player fights the nearest hostile living actor, and every engaged
living actor fights the player.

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
too. OpenSky has no combat group object: the actors that fight the player form one group, and each
NPC that fights another NPC forms a group of its own.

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
scales it, and for the player the difficulty's damage-to-player multiplier does too, at most 1.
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
