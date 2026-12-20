---
type: Subsystem
title: Dialogue mode
description: How OpenSky counts the talking time of an NPC after a conversation.
tags: [engine, dialogue, ai, packages]
---

# Dialogue mode

The game's rules are on [the Skyrim page](../../skyrim/dialogue/mode.md).

## In OpenSky

- Opening a conversation adds the dialogue mode time to the actor and to the player. A hello, a
  greeting, and each line of the conversation write the actor's countdown by the 1 second rule.
  The time comes from `fAIInDialogueModewithPlayerTimer`.
- Closing the conversation sets the player's countdown to 0. The actor keeps its own, and it
  drops by the frame time while the actor says no line of an open conversation.
- While the countdown is above 0, `IsInDialogueWithPlayer` is true for the actor, and activating
  it again opens the topic list without a new greeting.
- `openskycli game state social` shows each countdown under `dialogueMode`.

Combat lines, idle chatter, and scene lines do not write the countdown.
