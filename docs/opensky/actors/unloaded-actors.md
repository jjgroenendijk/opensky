---
type: Subsystem
title: Actors outside the loaded area
description: How OpenSky keeps actors on their package schedules while their cell is not loaded - the low-level pass, the placement at a new game, a Wait, and a Sleep.
tags: [engine, ai, packages, streaming]
---

# Actors outside the loaded area

The game's rules are on [the Skyrim page](../../skyrim/actors/unloaded-actors.md).

OpenSky runs the middle-low and the low levels. An actor that stands in the loaded worldspace is
middle-low; any other is low. When a level is due, every 0.3 / timescale game hours for the low
level, 54 game seconds at the default, a pass starts over each persistent placed actor of that
level that no loaded cell holds. The pass places the
actors in turn inside the frame budget ([AI process levels](../ai/ai-process-levels.md#in-opensky)):

1. It picks the actor's package by the same rules as for a loaded actor.
2. It finds the place of the package's first input that names one: a location (a reference,
   a linked reference, the editor place, or a cell), or a target that is one reference or one
   linked reference, such as the seat of a sit package. An "in cell" location is the actor's
   editor place when that cell is its own, else the cell's marker point. An
   input it cannot place, such as an alias, keeps the actor where it is.
3. An actor already in that cell and inside the location radius stays.
4. When the place is in a loaded cell and the actor is in an interior, the actor comes out of
   the loaded door that leads into its interior. The loaded package then walks it to the place.
5. Otherwise the actor is put straight at the place.

The pass covers every persistent placed actor, also when several actors share one base, as
the city guards do. A dead or disabled actor does not move. A moved actor keeps the worldspace
of its new cell, because a city world and Tamriel share grid coordinates.

A new game, a Wait, and a Sleep run steps 1, 2, 3, and 5 once for every such actor, one in a
loaded cell too. Step 4 is left out, so no actor walks out of a door then. The placement runs at
the first update after the new hour is set. Two examples:

- A new game in Riverwood at midday shows the blacksmith at his forge.
- After a Wait from 06:00 to 10:00 in the Riften market, the stall owners stand at their stalls.

The placement leaves an actor alone when it fights, is dead, talks, rides, follows a command,
or runs a scene's package. A package that names the player as its place, such as a follower's,
moves nobody.

An actor that is not persistent is placed the same way once, when its cell loads. The Riften
guards are such actors: the data places them together in one area, and each one starts at its
post when the city loads.

A quest alias's packages go before the actor's own, as for a loaded actor. An alias package
whose place OpenSky cannot find keeps the actor where it is.

For example, at 10:00 Brand-Shei's package names his stall in the Riften market. With the
player in the market, he comes out of the door of his house and walks to the stall. With the
player in Whiterun, he is put at the stall.

`openskycli game state packages <ref>` shows the last update under `offscreen`, and
`openskycli game debug time <hour>` or `debug rest <hours>` moves the clock that drives it.
