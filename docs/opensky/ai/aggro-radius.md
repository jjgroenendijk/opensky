---
type: Subsystem
title: Aggro radius
description: "How OpenSky runs the Aggro Radius Behavior rule each step."
tags: [engine, ai, combat, detection]
---

# Aggro radius

The game's rules are on [the Skyrim page](../../skyrim/ai/aggro-radius.md).

OpenSky runs the rule each step for every living actor that is not hostile and is not the
player's teammate:

- A distance of 0 is off. The target is the nearest noticed one of the player, the player's
  teammates, and other NPCs. The game's reaction test uses the actor's reaction to the player,
  and the player's Aggression, for the player's side; for an NPC, those of that NPC.
- The timer is `fWarningTimer`, the setting a guard uses too. The count and the attack follow the
  game's numbers.
- A warning starts once the actor has noticed the target. It goes on for 5 s after the actor last
  detected the target.
- A warning actor stops, turns, draws, and holds its head on the target. With a bow or a
  crossbow it turns to where its arrow would meet the target. A later turn by the race's angular
  tolerance waits until the running turn ends. The actor sheathes when the target leaves without
  a fight.
- The warned target has the highest look slot, above a dialogue target. When it leaves, it moves
  to the lowest slot for 5 s, so any other look target wins at once.
- An NPC target that the actor attacks becomes its foe, so the two fight. The actor stays
  neutral to the player.
- At each interval it says a Trespass line (`TRES`) when it faces the target within 20 degrees
  and detects it. If not, nothing is said or counted, and it tries again at each step. The game's
  80 degrees for a moving actor never apply, because a warning actor stands. An actor with no such
  line, such as a skeever, stays silent, and its warning counts.
- `GetActorAggroRadiusViolated` returns 1 while the actor warns. `GetTrespassWarningLevel`
  returns the largest of a guard's count, this count, and the trespass lines a home owner spoke in
  the player's present stay. It returns -1 for an actor that does not warn.
- The target is chosen again each step, so a nearer actor takes over at once.
- `state actors` shows each actor's zone as `aggro`.

## The Guard procedure

The [Guard procedure](package-schedules.md#procedure-machines) runs the same rule in its package,
with its own distances:

| Distance | Input |
| --- | --- |
| Warn | WarnOnlyRadius; the area's radius when it is missing |
| Warn/Attack | The radius of the RestrictedArea |
| Attack | ImmediateAttackRadius; 0 when it is missing |

- The distances run from the area's reference, as it stands now, or from the guard when the area has
  none. An area that is a cell has no limit, so every warning counts.
- At an area that is a point, the guard first looks for an intruder round that point, as far flat as
  up and down: the largest of the three distances, and at least 100 units. The guard must be in the
  point's cell or worldspace. While it warns, the point's cell counts as inside too.
- `AIGuardAdapter` gives the actors that may be an intruder: the player first, then the loaded actors
  that match SuspiciousOf, are not down, may not use the area's reference, and pass the reaction test.
  Detection tracks each of them, near or not. The machine then takes the first one that is inside the
  search and that the guard detects or detected a moment ago.
- While the guard warns, a suspect nearer to the centre takes the place of the intruder. The count of
  warnings goes on.
- The time between two warnings is `fWarningTimer`. It runs on while the guard speaks.
- When the warning starts, the guard draws and turns to the intruder. The combat loop makes the turn
  for both kinds of warning. A warning needs the guard to face and detect the intruder, as above.
- The weapon stays out when the guard attacks, or when another package takes over.
