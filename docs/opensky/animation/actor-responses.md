---
type: Subsystem
title: Actor response files in OpenSky
description: How OpenSky reads the meshes\responses text files that map behaviour graph events to actions.
tags: [format, animation, behavior, actors]
---

# Actor response files in OpenSky

The layout of the files is on [the Skyrim page](../../skyrim/formats/actor-responses.md).

## What OpenSky reads

OpenSky parses both files into a table of event to action, and asks the player's table first for
the player.

The rest of OpenSky knows the vanilla event names, such as `HitFrame`. So each event a graph sends
is translated first, by the action its line asks for. Example: a mod drops `HitFrame : HitFrameHandler`
and adds `myHit : HitFrameHandler`. Then `myHit` lands the blow, and `HitFrame` does nothing. A
payload stays: `myShake.0.5` with `CameraShakeHandler` is `CameraShake.0.5`.

These keep the name the graph sent: footstep tags, script events, waits of a script on an event,
the events an effect or furniture graph hears, and the furniture lines, which are looked up by
action. Events of doors and other objects are not translated, because the files are for actors.

## Commands

- `openskycli vfs cat` reads these files from the install.
