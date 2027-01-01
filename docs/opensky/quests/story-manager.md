---
type: Subsystem
title: Story manager
description: How OpenSky draws random quests, sets conditions, sends events, queues starts, and runs the start-game pass.
tags: [engine, quests, conditions, papyrus, runtime-state]
---

# Story manager

The game's rules are on [the Skyrim page](../../skyrim/quests/story-manager.md). The record layout
is on the [story manager records](story-manager-records.md) page.

## The walk

OpenSky draws the random quest of a node from the session's seeded random stream, so a seeded
session repeats.

Conditions are checked with the player as subject and event member `R1` as target.

## Events OpenSky fires

An event that does not set `L1` gets the current location of its `R1`, or of the player
when it has no `R1`.

`CLOC` is checked every 30 frames.

Events and the starts that scripts ask for run once per frame, by the
[rules of the queue](../../skyrim/quests/start-and-stop.md#the-queue). Each script start and each
`AFAV` event gets the next number of one counter, so the older one goes first. The other events
follow, one at a time.

The walk of an event, the alias fill, and the search of one alias each keep the place they got to.
So a later frame goes on from there. It reads the world as it is then. A test passes its own time
source, so the budget never decides a test's result.

OpenSky empties the queue at the first script step after a move of the player. Each teleport, door,
and script move counts, and the placement by a load does not.

`SendStoryEventAndWait()` waits for the walk of its event and answers with the result. Both
`SendStoryEvent` functions fail until the start-game pass of the new game is done.

## The actors of an event

The loaded actors stand for the game's list of actors with full AI processing. OpenSky updates the
list at each crime step and at each search. Actors that load in one step join in key order. The
game's order for them is not known.

Each guard keeps the [crimes it takes](../../skyrim/crime/reports.md#the-crimes-a-guard-takes) in
the world-state component `guardCrimes`. `ARRT` names the first one. The `GDCR` chunk saves it
([world chunks](../formats/save-world-chunks.md)).

## Start-game pass

OpenSky runs the same pass when the session starts, at a new game, and after each load. It
visits the quests by load-order FormID. A quest whose required alias does not fill gets a stored
state that is stopped, never run, and at no stage, so it does not run from its flag. The pass
after a load starts each start-game quest that has no stored state, and tries again each one
with that failed state. A quest that started is marked as run. Quests start first; then scripts
attach once; then each quest runs its start-up stage and starts its begin-on-start scenes. That
order lets a start-up stage fragment see the other start-game quests running. The first pass of a
new game leaves a mark in the world state, which switches the
[reserved rule](../../skyrim/quests/story-manager.md#start-game-pass) on for every later pass.

## State and saving

OpenSky keeps the time of the last start per quest and per node of the tree. The world-state
component is `storyManager`, keyed by the `QUST`, and a save stores it in the `SMNS` chunk
([script chunks](../formats/save-script-chunks.md)). The events that wait, their numbers, and the
mark of the start-game pass are one component on the player, `storyManagerState`. It is in the
`SMST` chunk.
