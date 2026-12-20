---
type: Subsystem
title: Random conversations and NPC social events
description: What OpenSky keeps of the NPC social events in a save.
tags: [engine, ai, dialogue, story-manager]
---

# Random conversations and NPC social events

The game's rules are on [the Skyrim page](../../skyrim/dialogue/random-conversations.md).

OpenSky keeps the social timer, the recent-partner timer, each body's timer, and a running
conversation with its partner, phase, and age. A load counts the times on from the clock at
the load. Like the game, it keeps no recent-partner list. It also keeps no fight watchers and
no hello look targets, which the next pass finds again.
