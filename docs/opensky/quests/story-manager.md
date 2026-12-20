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

`QSTR` is sent by OpenSky when the queued start has finished.

`CLOC` is checked every 30 frames.

`SendStoryEventAndWait()` returns at once with the result, because the walk is synchronous.

OpenSky sends the same events from play. A start that a script asks for waits in a queue of
its own and runs on later frames ([quest state](state.md#starting-a-quest)). `QSTR`
is sent when that start has finished, only for the record and for mods.

## Start-game pass

OpenSky runs the same pass when the session starts, at a new game, and after each load. It
visits the quests by load-order FormID. A quest whose required alias does not fill gets a stored
state that is stopped, never run, and at no stage, so it does not run from its flag. The pass
after a load starts each start-game quest that has no stored state, and tries again each one
with that failed state. A quest that started is marked as run. Quests start first; then scripts
attach once; then each quest runs its start-up stage and starts its begin-on-start scenes. That
order lets a start-up stage fragment see the other start-game quests running.

## State and saving

OpenSky keeps the time of the last start per quest, with a count that nothing reads. The world-state
component is `storyManager`, keyed by the `QUST`, and a save stores it in the `SMQS` chunk
([world chunks](../formats/save-world-chunks.md)).
