---
type: Game Behaviour
title: Raising a corpse
description: "How a Reanimate effect raises a corpse, what a save keeps, and what happens to a raised actor when its cell unloads, the player travels, or the effect ends far away."
tags: [engine, magic, actors, save]
---

# Raising a corpse

A Reanimate effect raises a corpse in this order:

1. The corpse becomes persistent, so it stays in memory until the effect is removed.
2. Its health is made full.
3. The [get-up clip](../animation/actor-state-graph.md) starts. It lasts 5.83 seconds. There is no
   test for water, so the same clip plays in water.
4. The clip sends `GetUpEnd` near 5.58 seconds. Only now does the actor count as alive, so only now
   can it move and fight. Before that it counts as dead.
5. When the effect ends, the actor dies again.

At the High [process level](../ai/ai-process-levels.md), an actor with no usable graph or no body is
alive at once, with no clip. A corpse at a lower level when the effect starts never becomes alive.
The effect still runs to its end.

The time of the effect starts with the effect, not with `GetUpEnd`. When the effect ends before
`GetUpEnd`, the body goes limp and stays dead. The game does not count a second death (inferred).

A script's `Resurrect` is different. No get-up clip plays, the graph goes back to its default state,
health is full, and the actor stands at once. An actor that is not loaded changes its state, and
stands when it loads.

## A save during the clip

- The save holds the actor as dead. It also holds who raises it, the spell, a mark for "is getting
  up", and the state and time of the clip. After `GetUpEnd` the save holds the actor as raised.
- The load puts the clip back at its saved time, and the mark stops the load from making the body a
  ragdoll. The bodies follow the clip and the capsule is in the world. The rise goes on, and the
  actor lives at `GetUpEnd`.
- The load puts the body at the saved place and heading of the actor. That is the place at the start
  of the clip, plus any movement the clip itself made before the save.
- The save does not hold how far the fade from the ragdoll pose has gone. The load most likely shows
  the pose of the clip in full at once (inferred).
- The save holds the elapsed time of the effect. An effect of 60 seconds that is saved after
  4 seconds has 56 seconds left.

## When the cell goes away during the clip

The result follows the process level of the actor:

| Change of level | Result |
| --- | --- |
| High to Middle-high: the cell detaches, but its bodies are still in memory | The rise ends at once, and the actor is alive. The spell of the perk entry Apply Reanimate Spell is applied then too |
| High to Middle-low or Low: the body is gone first | The game forgets the rise, and the actor stays dead |

The first row holds for every move of the player that detaches the cell: a walk, a door, a fast
travel, or a `MoveTo`. The [detach always comes
first](../world/cells-in-memory.md#moves-of-the-player), also when the cell unloads in the same
move. When the cell stays attached, as after a short `MoveTo`, nothing changes and the clip goes on.

The second row needs a direct drop. It happens to an actor of the worldspace's persistent cell that
is more than 40960 units from the player, or to one whose body is already gone. Then the effect does
not end. It waits for a living actor until its normal end, keeps its place in the command limit, and
never raises the corpse again. Its end makes the body limp, with no second death. A new cast can
raise the corpse.

## A raised actor far from the player

The unload of its cell does not kill a raised actor, and neither does the next load. It stays in
memory at the Low level, alive, and runs its packages. The unload sends no `OnDying` and no
`OnDeath`. An actor raised by the player has a package that follows the player.

- The effect is in the list of the caster, so for the player it counts down all the time.
- The actor counts in the command limit all the time. When a new raise goes over the limit, the
  effect that has run longest ends first.
- All effects of an NPC caster end when that NPC drops to Middle-low or Low. Its raised actor dies
  then.
- When the player comes back, the actor stands or walks at the place its package brought it to. No
  get-up clip plays. The unload does not change its health.

When the effect ends while the actor is away, the actor is killed there, as in
[the second death](#the-second-death). The actor is no longer persistent, so it leaves memory as a
corpse when its cell is not in memory (inferred).

```mermaid
stateDiagram-v2
    state "Corpse" as C
    state "Getting up, counts as dead" as G
    state "Alive, loaded" as A
    state "Alive, unloaded" as U
    C --> G: effect starts at High
    G --> A: GetUpEnd, or the cell detaches
    G --> C: effect ends, or direct drop below Middle-high
    A --> U: cell unloads
    U --> A: cell loads
    A --> C: effect ends
    U --> C: effect ends
```

## The second death

A raised actor dies again when the effect ends, or when someone kills it before that. The essential
and protected marks are off while an actor is raised, so any killer can kill it.

When the effect ends, the death has **no killer**. The stored killer of the first death is replaced
with none. In a fight the killer is the one who made the kill. A kill by a teammate of the player
counts as a kill by the player, and a kill by a commanded actor counts for its commander.

| Result | The effect ends | Killed in a fight |
| --- | --- | --- |
| `OnDying` | Yes, with no killer | Yes, with the killer |
| The weapon can drop | Yes | Yes |
| The dead count of the base rises by 1 | Yes | Yes |
| The Kill Actor story event, at the dying moment. A base with the "simple actor" flag sends none | Yes, with no killer | Yes, with the killer |
| The player's statistics, such as "People Killed" | No | Yes, again, when the player is the killer |
| The perk entry for a kill, and the relationship change of the victim's friends | No | Yes, when the player is the killer |
| Death items | No | No |
| `OnDeath` | No | No |
| A murder | No | No, never |

A murder needs a crime faction of the victim, and a commanded actor counts as having none. An
assault has no such exception: a hit can still be an assault, within the normal limits for an actor
that is hostile already and for friendly hits.

No witness adds gold for that assault at the blow, because the raised actor has no crime faction.
One exception: when the raised reference itself has an owner, the crime faction of that owner is
charged. Gold can still come later. A witness that detected the player keeps the crime in mind:

1. At an update it turns on the player, when it also detects the victim and is either hostile to the
   player already, or would help the commander of the victim and not the player.
   It becomes angry, starts combat, and gets a search point of 40 s at the player's place.
2. At its next update, one time, it can charge its own crime faction with the assault value of that
   faction. It must be in combat and
   [searching](../crime/violent-crimes.md#the-later-charge-of-a-witness), and the crime must have no
   gold yet. It need not be a guard. After this test it forgets the crime.

Example: a necromancer raises a bandit, and the player hits the bandit. Two citizens of Whiterun
detected the blow, now detect only the bandit, and would help the necromancer. The combat group of
citizen A is already searching. Citizen B is in no fight. Both start combat. At the next update A
charges the assault value of Whiterun, and Whiterun is an enemy for 24 game hours. B adds nothing.

When the player raised the actor, no witness turns this way, because to help the commander is to
help the player.

The first dead moment sets a mark "death already handled", and the rise keeps it. With the mark, the
next dead moment only makes the actor dead. The mark is in the save. A script's `Resurrect`, a
script's `Reset`, the respawn of a cell reset, the reuse of a temporary actor, and the return to the
start state before a load clear it. The resurrect step does not change an actor with the "Starts
Dead" flag, so that one keeps the mark.

### The soul

An actor has a mark "soul already taken". It is set only when a gem was really filled. When the
player had no fitting gem at the first death, the mark is not set.

- With the mark, a Soul Trap fills no gem and shows no message. A new Soul Trap is refused at its
  start.
- Without it, the second death can fill a gem. Its size is worked out as for the first death.
- The mark is lost when the actor drops to the Middle-low or Low process level, as when its cell
  unloads. It is most likely not in the save (inferred). So the same actor can then fill a second
  gem.

Example: the player traps and kills a bandit, which fills a common gem, and raises the body in the
same cell. When the spell ends, no gem is filled.

## Travel with the player

- Fast travel: after the arrival the game goes through the actors of all four levels. It moves each
  living actor whose follow target is the player, and puts it behind the player. The target comes
  from the running follow package or from a stored follow target. The teammate mark and the distance
  play no part. So a raised actor goes along. One in the get-up clip goes along only when its cell
  detaches, because that makes it alive first.
- Door: no actor moves together with the player. The raised actor walks to the door with its own
  package and uses it. In the clip, the detach makes it alive, and then it follows.
- `MoveTo` on the player: no step moves the followers. The actor comes by its own package, if it
  can.

An actor raised by an NPC follows that NPC.
