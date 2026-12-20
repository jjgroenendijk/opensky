---
type: Subsystem
title: Creature sounds
description: "How OpenSky plays creature sounds: clip cues through the footstep set, and the actor loops."
tags: [engine, audio, creatures, footsteps]
---

# Creature sounds

The game's rules are on [the Skyrim page](../../skyrim/audio/actor-sounds.md).

## Clip cues come from the footstep set

OpenSky looks the cue name up in the actor's own footstep set ([footstep
sounds](footstep-sounds.md)), as it does for a step. `openskycli footstep --set
NPCWolfFootWalkFootstepSet` prints each cue with its sound file. The scrib's bite makes no sound in
OpenSky either.

## Loops

OpenSky plays the conscious loop while the actor is alive and not unconscious, and the movement
loop only on its event. Each loop follows the actor and stops when the actor dies, moves away,
or unloads. Only the nearest `ActorLoopPlan.actorLimit` actors within `ActorLoopPlan.reach`
units play their loops. Both values are OpenSky's; the game's rule is not known.

`state actors` shows each actor's `soundLoops` by editor ID.

## Commands

- `openskycli reference listen` records what the reference game plays.
