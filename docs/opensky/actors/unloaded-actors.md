---
type: Subsystem
title: Actors outside the loaded area
description: How OpenSky keeps actors on their package schedules while their cell is not loaded - the low-level pass, the steps of a rest and a fast travel, and the placement on the navmesh.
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

A flyer needs no path for an Orbit, a Hover, a Sit on a perch, or a Patrol over Sky Markers. It moves
in straight legs at the plain speed of its race's flying type, by the
[rules of the game](../../skyrim/world/dragon-package-flight.md#without-3d). The speed is that of a
run when the actor ran at its last loaded moment. `openskycli game state packages <ref>` then starts
the step with `flies`.

When the path leads through a door into a loaded cell, the actor stops at the arrival point there,
and the full version of its package walks it on in view.

The pass covers every persistent placed actor, also when several actors share one base, as
the city guards do. A dead or disabled actor does not move. A moved actor keeps the worldspace
of its new cell, because a city world and Tamriel share grid coordinates.

The running package goes along when an actor changes between loaded and unloaded. The step goes on
in its other version. A patrol keeps its marker, a Wait its time, and an Activate its count, and no
package fragment runs again.

A walker whose cell unloads goes on from the point it reached. It keeps the place that a script or a
door gave it instead, when that place is in another interior or worldspace.

While an actor is loaded, its movement holds the place where it stands. A script's `MoveTo` ends the
walk at the target ([the rule](../../skyrim/scripting/papyrus-moveto.md#other-actors)). When an
actor's cell loads again, the place in the world state counts, not the place it held before. The
held place stays only while the scene on screen is older than it.

## Respawn by time

Each pass of the low level first tests the dead actors
([the rules](../../skyrim/actors/timed-respawn.md)). It covers the same persistent placed actors.
OpenSky keeps no hour for each actor. It uses the hour at which the player left the cell the body
lies in ([cell reset](../world/cell-reset.md#when-a-cell-resets)). An actor whose cell has no hour
comes back at once. An actor in a cell that a script flagged for a reset waits for that reset.

Outdoors the persistent cell of the last worldspace counts as loaded, also while the player is in
an interior. The streamer keeps the name of that worldspace.

## Time skips

The [rules of the game](../../skyrim/actors/unloaded-actors.md#time-skips) for a Wait, a Sleep, and
a fast travel run in `PackageCoordinator+TimeSkips.swift`. In each step of 900 game seconds:

1. The loaded actors walk on along the paths they have. They run no package.
2. The middle-low actors update. The low actors update at each full hour.
3. All paths these actors asked for are searched, without a time budget, so the next step uses them.

An actor keeps its level for the whole rest. At the first update after the rest every actor picks
its package, and then the respawns by time run. A fast travel updates each level once, with the real
seconds of the trip.

OpenSky has no middle-high level, so that part of the rules does nothing here.

## Placement

An actor is put on the navmesh when it comes into the loaded area, at the end of a rest, and at a new
game ([the rules](../../skyrim/actors/unloaded-actors.md#arriving-in-the-loaded-area)). The place is
read before the package of the actor runs, because a Travel step that starts inside its place ends at
once. The random points have a fixed seed from the clock and the actor, so the same save gives the
same places.

The placement leaves an actor alone when it sits, flies, fights, is dead or down, talks, rides,
follows a command, or runs a scene's package. A loaded save places nobody.

An actor that is not persistent is put straight at the place of its package once, when its cell
loads. The Riften guards are such actors: the data places them together in one area, and each one
starts at its post when the city loads.

A quest alias's packages go before the actor's own, as for a loaded actor.

For example, at 10:00 Brand-Shei's package names his stall in the Riften market. With the
player in the market, he walks through his house to its door, comes out, and goes on to the stall.
With the player in Whiterun he walks the same way, unseen.

`openskycli game state packages <ref>` shows the last update under `offscreen`: `stays`,
`walks`, or `placed`, with the actor's cell. `openskycli game debug time <hour>` or
`debug rest <hours>` moves the clock that drives it.
