---
type: Game Behaviour
title: Clips that drive the body
description: Which animations move a fighter's body themselves, whether the fighter may turn meanwhile, and from where its path goes on afterwards.
tags: [game, combat, ai, animation, movement]
---

# Clips that drive the body

The game normally moves an actor along its path, and the animation only shows the steps. Some clips
move the body themselves. Example: a power attack carries the attacker forward by the lunge of the
clip. The [combat movement](movement.md#moving-while-something-else-runs) pauses during such a clip.

## Humans

| What the player sees | The clip moves the body | An NPC may still turn |
| --- | --- | --- |
| Stagger | Yes | No |
| Going down into bleedout, and getting up from it | Yes | No |
| Two-handed ritual spell | Yes | No, except while a held aimed ritual spell streams |
| Whirlwind Sprint, and the change into a werewolf or a Vampire Lord | Yes | No |
| Combat idle in place, turn on the spot, reaction to a bump, furniture | Yes | No |
| Bash with a shield or torch while the other hand is ready for magic | Yes | No |
| Any other bash with a held item, and a bash out of a sprint | Yes | Yes |
| Power attack, in every direction and in place, with weapons or fists | Yes | Yes |
| Attack out of a sprint, attack while sneaking, attack with both weapons at once | Yes | Yes |
| Dodge to the side or back, and the roll out of a sneaking sprint | Yes | Yes |
| Shout by an NPC | Yes | Yes |
| Normal attack, block, cast, bow, recoil | No | The game moves and turns the NPC |

A paired move, such as a killing move, moves the actor by its own rule. A knockback that throws the
body is physics, not a clip.

## Creatures

Creatures use such clips much more:

- The clip moves the body and turning is allowed: the normal and power attacks of bears, wolves,
  sabre cats, trolls, and draugr, and a giant's swing up to its hit.
- The clip moves the body and turning is not allowed: stagger, recoil, bash, taunt, getting up,
  turning on the spot, the end of a troll's or giant's attack, a chaurus bite, and every ground
  attack of a dragon.

## The path afterwards

- The path is not cancelled. The game keeps how far along it the NPC was, and from there it looks
  only forward.
- The walk goes on at the nearest point of the rest of the path, measured from where the NPC now
  stands. The search stops early at a stretch less than 10 units away.
- So the NPC never walks back to where the clip began. When the clip carried it ahead or round a
  corner, it skips that part.
- When the clip carried it past the end, it goes on at the end of the path.
