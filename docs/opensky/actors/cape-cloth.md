---
type: Subsystem
title: Cape cloth
description: How OpenSky runs the Vampire Lord's cape cloth - the setting, the state read, and how the solved positions reach the GPU.
tags: [engine, actors, animation, cloth]
---

# Cape cloth

The game's rules are on [the Skyrim page](../../skyrim/actors/cape-cloth.md).

## In OpenSky

The setting "Cape cloth" turns the cloth on or off; off holds the cape at its rest pose. `openskycli
game state cloth` lists the loaded capes and how many moved in the last frame that had time. A
paused frame keeps that record, so a paused game still shows which capes move. For a cape that did
not move, it says what was missing: the player's body, its pose, the actor, the actor's pose, or the
cape's bone in that pose. An NPC's cape follows the actor where it draws: its live position, and its
scale times its height. The solved positions reach the GPU as per-vertex offsets that are added
before skinning, the same buffer face morphs use. The box that sizes the body
capsule is read when the actor's parts are assembled, so the first step already has it.
