---
type: Subsystem
title: Random conversations and NPC social events
description: How the social pass picks partners, watchers, and finders, and what a save keeps.
tags: [engine, ai, dialogue, story-manager]
---

# Random conversations and NPC social events

The game's rules are on [the Skyrim page](../../skyrim/dialogue/random-conversations.md).

`SocialEventCore` runs once a frame over the loaded actors, which are all at the High level in
OpenSky. It keeps them in the order they loaded, and the last one takes the place of one that
unloads. The partner search reads that order.

Each actor has its own detection pass, every 1 to 2 s. Only in that pass it starts to watch a fight
or reacts to a body. The pass reads the stored detection value of the pair, and 0 is enough.
Without a detection runtime it uses the line of sight.

A held package stands in for the packages that the game makes: the wait, Spectator, and ReactToDead
packages. A walk to a partner or a body uses the preferred speed of the actor's own package.

## What a save keeps

OpenSky keeps the social timer, the recent-partner timer, each body's timer, and a running
conversation with its partner, phase, and age. A load counts the times on from the clock at
the load. Like the game, it keeps no recent-partner list. It also keeps no fight watchers and
no hello look targets, which the next pass finds again.
