---
type: Subsystem
title: Actors outside the loaded area
description: How OpenSky keeps actors on their package schedules while their cell is not loaded - the low-level pass, the placement at a new game, a Wait, and a Sleep.
tags: [engine, ai, packages, streaming]
---

# Actors outside the loaded area

The game's rules are on [the Skyrim page](../../skyrim/actors/unloaded-actors.md).

OpenSky runs the middle-low and the low levels. An actor that stands in the loaded worldspace is
middle-low; any other is low. When a level is due, a pass starts over each persistent placed actor
of that level that no loaded cell holds. The pass updates the actors in turn inside the frame
budget ([AI process levels](../ai/ai-process-levels.md#in-opensky)). One update:

1. The actor picks its package: a low one at every update, a middle-low one by the hour rule.
2. The procedure tree of the package runs in the cheap versions of its
   procedures ([the table](../ai/ai-process-levels.md#the-cheap-versions)).
3. A procedure that wants the actor elsewhere asks for a path. The path runs over the navmesh map
   of the whole load order, through doors the actor may pass. OpenSky searches one path in each
   frame, and more while the budget lasts, so a walk starts at the actor's next update.
4. The actor moves along its path by its race's plain speed times the real seconds since its last
   update. It takes a load door at once.

When the path leads through a door into a loaded cell, the actor stops at the arrival point there,
and the full version of its package walks it on in view.

The pass covers every persistent placed actor, also when several actors share one base, as
the city guards do. A dead or disabled actor does not move. A moved actor keeps the worldspace
of its new cell, because a city world and Tamriel share grid coordinates.

The running package goes along when an actor changes between loaded and unloaded. The step goes on
in its other version. A patrol keeps its marker, a Wait its time, and an Activate its count, and no
package fragment runs again.

## Respawn by time

Each pass of the low level first tests the dead actors
([the rules](../../skyrim/actors/timed-respawn.md)). It covers the same persistent placed actors.
OpenSky keeps no hour for each actor. It uses the hour at which the player left the cell the body
lies in ([cell reset](../world/cell-reset.md#when-a-cell-resets)). An actor whose cell has no hour
comes back at once. An actor in a cell that a script flagged for a reset waits for that reset.

Outdoors the persistent cell of the last worldspace counts as loaded, also while the player is in
an interior. The streamer keeps the name of that worldspace.

## Placement

A new game, a Wait, and a Sleep put every such actor straight at the place of its package, one in
a loaded cell too. The place is that of the package's first input that names one: a location, or a
target that is one reference, such as the seat of a sit package. An actor already inside the place
stays. The placement runs at the first update after the new hour is set. Two examples:

- A new game in Riverwood at midday shows the blacksmith at his forge.
- After a Wait from 06:00 to 10:00 in the Riften market, the stall owners stand at their stalls.

The placement leaves an actor alone when it fights, is dead, talks, rides, follows a command,
or runs a scene's package. A package that names the player as its place, such as a follower's,
moves nobody.

An actor that is not persistent is placed the same way once, when its cell loads. The Riften
guards are such actors: the data places them together in one area, and each one starts at its
post when the city loads.

A quest alias's packages go before the actor's own, as for a loaded actor.

For example, at 10:00 Brand-Shei's package names his stall in the Riften market. With the
player in the market, he walks through his house to its door, comes out, and goes on to the stall.
With the player in Whiterun he walks the same way, unseen.

`openskycli game state packages <ref>` shows the last update under `offscreen`: `stays`,
`walks`, or `placed`, with the actor's cell. `openskycli game debug time <hour>` or
`debug rest <hours>` moves the clock that drives it.
