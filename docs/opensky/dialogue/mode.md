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
- Closing the conversation sets the player's countdown to 0. The actor's own drops by the frame time
  while the actor says no line of an open conversation.
- While the countdown is above 0, `IsInDialogueWithPlayer` is true for the actor, and activating
  it again opens the topic list without a new greeting.
- `openskycli game state social` shows each countdown under `dialogueMode`.

## A close

`ConversationClose` names what closed the menu, and `DialogueCoordinator.closeConversation` runs the
rules and returns the last words.

| Close | When | After it |
| --- | --- | --- |
| `goodbye` | A response with the goodbye flag ended | The package at once, and a new greeting timer |
| `leaving` | The back key, nothing left to offer, no choice in time, or the player was moved | A walk-away or `GBYE` line. The speaker stands for at most 5 seconds |
| `dismissed` | The speaker died or left | The voice stops, and the package goes on at once, with no line |

- The stand and the countdown are one timer. While the speaker stands, `PackageCoordinator` keeps
  its package suspended (`stand(_:)`). `advanceDialogueMode` returns the command that ends the stand
  when the countdown is over. A script's `EvaluatePackage` ends it too.
- After the close the menu follows the voice of the speaker. When the voice ends, `lineEnded(by:)`
  ends the stand, and then the waiting `GBYE` line plays.
- A barter or container menu opens over the conversation. When it closes, `menuAboveClosed()` cuts
  the line and goes on with the next part.
- During the first greeting the back key skips the line, like the accept key.
- The menu tells the coordinator each frame whether the voice or a face at the emotion value 50 holds
  the countdown (`holdsCountdown`), and closes itself when `countdownRanOut` is set.
- The look at the player needs no step of its own: a target that leaves its look slot stays the
  default target for 5 seconds.

Combat lines, idle chatter, and scene lines do not write the countdown.
