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
the player. Its other event handling matches event names
directly ([animation events](animation-events.md)).

## Commands

- `openskycli vfs cat` reads these files from the install.
