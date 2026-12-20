---
type: Subsystem
title: Dialogue camera and speaker focus
description: How the speaker is stopped, turned, and held while a conversation runs.
tags: [engine, dialogue, camera, npc, packages]
---

# Dialogue camera and speaker focus

The turn of the view is on [the Skyrim page](../../skyrim/camera/dialogue.md).

## Speaker focus

Starting a conversation stops the speaker, turns it to face the player, and holds its package.
Leaving gives all three back. Each change goes through the system that already owns that thing,
so nothing here can disagree with what the AI does on the next frame.

| What | How | On release |
| --- | --- | --- |
| Walking | The mover stops where it stands | Nothing. A resumed package asks for its own movement |
| Facing | A facing hold in the movement runtime | The hold ends. The actor keeps the direction it reached |
| Package | The package is suspended | The suspension lifts, and the package is selected again |

The facing hold turns the whole actor in place, at the same turn rate a walking actor uses. It
sends a "standing still" drive every frame, so the animation keeps the idle clip. It does not
count against the limit of eight movers. A turn has no path, no collision sweep, and no new
search, so the CPU budget that limit protects does not apply ([navigation](../ai/navigation.md)).
Starting a walk ends a hold, and starting a hold ends a walk, because one yaw has one owner.
During the conversation the speaker turns its head toward the player
([head tracking](../animation/head-tracking.md)).

Suspension is a latch, not a saved plan. While an actor stood in a conversation, the world moved
on. On release it needs the package its schedule names now. So the package is selected again from
scratch, as after [combat](../combat/loop.md).
