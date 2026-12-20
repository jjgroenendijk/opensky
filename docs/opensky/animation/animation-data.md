---
type: Subsystem
title: Animation data text files in OpenSky
description: How OpenSky reads the animationdata text files to move an actor into and out of furniture.
tags: [format, animation, behavior]
---

# Animation data text files in OpenSky

The file layouts are on [the Skyrim page](../../skyrim/formats/animation-data.md).
OpenSky reads them to move an actor into and out of furniture
([furniture](../world/furniture.md)).

OpenSky tries each project of an actor's folder and takes the first that knows the clip.

Before the first key the actor has not moved, so OpenSky adds a key of no motion at time 0
and interpolates between keys: linearly for the offset, by slerp for the turn. When one index
appears in more than one block, OpenSky keeps the first.
