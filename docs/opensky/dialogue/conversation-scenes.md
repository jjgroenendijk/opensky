---
type: Subsystem
title: Conversation scenes
description: How OpenSky starts conversation scenes, brings the partners together, and turns the speaker.
tags: [engine, dialogue, quests, runtime-state]
---

# Conversation scenes

The game's rules are on [the Skyrim page](../../skyrim/dialogue/conversation-scenes.md).

In OpenSky, a conversation scene whose partners are free, and whose speaker has a loaded body, asks
the [social pass](../../skyrim/dialogue/random-conversations.md#walking-together) to bring them
together. The first partner walks to the second, by the same distances as after an `ADIA` event.
After it asked for the walk, the scene pauses for 2 seconds. This is the value of
`fAIWalkAwayTimerForConversation`, which OpenSky does not read. It begins when the two stand
together. Before each line of any scene, the speaker turns to its listener: the action's look
target, or the other partner of a conversation scene. The line starts within 20 degrees, or 80
degrees while the speaker walks. The trace of `openskycli game state scenes` shows "waiting for its
partners to meet" and "speaker turns to the listener".

A partner with no loaded body does not stop the walk. When a loaded cell holds the partner's
place, the speaker walks there once. The two never count as met, so the scene neither begins
nor ends, as in the game.

- One pair walks together at a time. A pair that has not met after 30 seconds gives its turn to
  another scene and tries again 60 seconds later. A line waits at most 3 seconds for its speaker
  to turn. These times are OpenSky's choices ([unverified values](../unverified-values.md)).
