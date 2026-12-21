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
- The timer, the count, and the attack follow the game's numbers above.
- A warning actor stops, turns, draws, and holds its head on the target. With a bow or a
  crossbow it turns to where its arrow would meet the target. It sheathes when the target
  leaves without a fight.
- The warned target has its own look slot, below a dialogue target and above a script target.
  When the warning ends, the slot keeps the target for 5 s more. The target then moves to the
  default slot, unless another default target is there, so any other look target wins.
- An NPC target that the actor attacks becomes its foe, so the two fight. The actor stays
  neutral to the player.
- At each interval it says a Trespass line (`TRES`) when it faces the target within 20 degrees
  and detects it. An actor with no such line, such as a skeever, stays silent.
- `GetActorAggroRadiusViolated` returns 1 while the actor warns. `GetTrespassWarningLevel`
  returns the larger of a guard's count and this count.
- The target is chosen again each step, so a nearer actor takes over at once.
- `state actors` shows each actor's zone as `aggro`.
