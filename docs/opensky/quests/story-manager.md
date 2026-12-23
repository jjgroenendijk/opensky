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

Conditions are checked with the player as subject and event member `R1` as target. OpenSky
chose these: the wiki does not say what Subject means for a story-manager node, and in the
vanilla trees the conditions that matter use the Event Data run-on.

## Events OpenSky fires

OpenSky gives the event data members in the order of the list on each Creation Kit wiki page.

An event that does not set `L1` gets the current location of its `R1`, or of the player
when it has no `R1`.

`CLOC` is checked every 30 frames.

Events and the starts that scripts ask for share one queue, which runs once per frame with a budget
of 2 ms. Script starts go first, then the other events, one at a time in the order they were sent.
`SendStoryEventAndWait()` waits for the walk of its event and answers with the result. A test passes
its own time source, so the budget never decides a test's result.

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
mark of the start-game pass are one component on the player, `storyManagerState`. It is in the `SMST`
chunk.
