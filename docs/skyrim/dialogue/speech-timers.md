---
type: Game Behaviour
title: Speech timers
description: The game settings that hold back the lines an NPC says on its own, outside a conversation.
tags: [game, dialogue, timers]
---

# Speech timers

Some lines an NPC says on its own, outside a conversation. Game settings from the install hold
them back. The CK wiki "Category:Settings" (<https://ck.uesp.net/wiki/Category:Settings>)
describes the first three.

| Setting | Install | Use |
| --- | --- | --- |
| `fGameplayVoiceFilePadding` | 0.5 s | "seconds of silence that Skyrim inserts between consecutive voice lines": added to every line's length, with or without a voice file. The wiki lists 0.25, the program default; `Skyrim.esm` sets 0.5 |
| `fAIForceGreetingTimer` | 3 s | The gap between two pursuit lines of one actor ([below](#pursuit-lines)). The wiki says "Time until an NPC can initialize a force greeting again", but a package's [force greet](../ai/force-greet-procedure.md) does not read it |
| `fAIGreetingTimer` | 5 s | "Time until an NPC can greet again": one speaker's next hello (`HELO`). A conversation that closes with a goodbye, a walk-away line, and a [comment on the player](player-comments.md) set it too |
| `fAIExclusiveGreetingTimer` | 2.5 s | After any hello or [comment on the player](player-comments.md), no other NPC greets for this long |
| `fAIMinGreetingDistance` | 150 | A hello needs the player this close. Not in `Skyrim.esm`; the wiki value |
| `fCombatDialogueAttackMinElapsedTime`, `...Max...` | 5 s, 10 s | After an attack or hit line, the speaker's next one of that kind waits a seeded time in this window |
| `fCombatDialogueTauntMinElapsedTime`, `...Max...` | 10 s, 30 s | The same window for taunts (`TAUT`) |
| `fCombatSpeakAttackChance` | 0.01 | The chance an NPC's landed blow speaks an `ATCK` line |
| `fCombatSpeakHitChance` | 0.01 | The chance an NPC hit by a blow speaks a `HIT_` line |
| `fCombatSpeakHitThreshold` | 0.01 | A blow or arrow speaks a hit line only when its damage is at least this share of the target's maximum health. A spell hit carries no damage, so it always may |
| `fCombatSpeakTauntChance` | 0.01 | Read as a chance per 1/60 s, so a fighter taunts about once every 1.7 s of open window. Not in `Skyrim.esm`; the wiki value |
| `fIdleChatterCommentTimer`, `...Max` | 10 s, 20 s | After one NPC near the player says an idle line (`IDLE`), every NPC waits a seeded time in this window |
| `fCommentOnPlayerActionsTimer` | 20 s | After a [comment on the player](player-comments.md#the-wait), no NPC comments on any act for this long |
| `fCommentOnPlayerKnockingThings` | 40 s | No effect: the game never uses the value |
| `fBumpReactionSmallWaitTimer` | 3 s | One speaker's next bump line (`ACAC`); the bump rule is in [bump reactions](../combat/bump-reactions.md) |
| `fSpeechDelay` | 0.1 s | A line said outside a conversation starts this long after it is chosen |
| `fSubtitleSpeechDelay` | 8 s (1.5 s program default) | The length of a line said by a reference that is not an actor and whose response has no voice path; also the fallback when speech fails. No code reads `fDialogSpeechDelaySeconds` |
| `fAIDefaultSpeechMult` | 0.15 s (0.05 s program default) | Per character of response text, for a line with no voice length, plus the padding, with no lower or upper limit. With no response, 20 characters: 3.5 s |
| `fRandomSceneAgainMinTime`, `...MaxTime` | 10 s, 30 s | One global gap between conversation scenes that the actor dialogue event starts, [set to 0](conversation-scenes.md#the-gap) when one ends. It has no link to "Repeat while true" ([scenes](scenes.md)) |
| `fAIWalkAwayTimerForConversation` | 2 s | Such a conversation scene waits this long after its last phase before it ends. Nothing else reads it |

## What a load does

A load first sets everything to 0. Then it writes the values of the save.

| Value of one actor | After a load |
| --- | --- |
| Conversation countdown, `fAIGreetingTimer` wait | From the save |
| `fAIExclusiveGreetingTimer` wait | 0. It is not in the save |
| Idle chatter, social, and recent-partner timers | From the save |
| Waiting request, "in a conversation" mark, time of the last conversation step | From the save |
| List of recent partners | Empty |
| Delay and wait of a small bump | From the save, and the time left goes on |

An actor without High level data in the save starts with 0 or "none" for all of them.

| Value of the whole game | After a load |
| --- | --- |
| The 20 s wait after a comment on the player | 0, so a comment can come at once |
| The gap between two conversation scenes | From the save, with the scene. Else 0 |
| The menu's speaker, the last speaker, and an end script that waits | Cleared. That script never runs |

Whether a save holds the waits for combat lines was not found.

## Pursuit lines

Two packages that the game makes itself use `fAIForceGreetingTimer`: the pursuit after a crime and
the trespass warning in a home. In them the pursuing actor says a line of the subtype `PURS` to its
target. The timer belongs to that actor. It counts real time only at the High [process
level](../ai/ai-process-levels.md), while the actor is not speaking and detects the player. The line
comes when the timer is below 0, and the timer then goes back to 3. No line is said while an actor
is in the dialogue menu.

Example: a guard who runs after the player calls out about every 3 s, plus the length of the line,
until he arrives.

## Lines said by a script or a scene

A non-actor `Say` lasts its sound length plus the padding, and a result of 0 or less becomes 2 s.
The time counts from the first update after the sound has loaded. The text shows when the line is
said to the player, or when its output model has no place in the world; else the distance rule
holds.

A `Say` with several responses keeps the chosen list. When a response ends, or is cut short, the
next one plays, and the topic is not looked up again. For a speaker that is not an actor, the output
model and the "in the head" choice of the call count only for the first response. A later one uses
the model of its own `INFO`, else the normal 3D dialogue model.

A
per-actor state bit skips the padding; what sets it is not known. A scene with "Repeat while true"
goes back to phase 1 at once, with no wait, when its conditions pass after the last phase, and
ends when they fail.

The walk-away wait belongs only to a two-actor conversation scene that the actor dialogue event
starts. Its timer is set to `fAIWalkAwayTimerForConversation` when the scene starts, and counts
down by the frame time only after the scene has passed its last phase. When it reaches 0, the
"Repeat while true" check runs, or the scene ends. Every other scene has no timer and makes that
check at once. When a chosen actor is busy, the next random conversation may start no earlier
than 1 s later.

```mermaid
stateDiagram-v2
    [*] --> Phases: scene starts, timer = 2 s
    Phases --> WalkAway: last phase done
    WalkAway --> WalkAway: timer -= frame time
    WalkAway --> Check: timer <= 0
    Check --> Phases: repeat while true and conditions pass
    Check --> [*]: else the scene ends
```

`fCombatSpeakTauntChance` and `fAIMinGreetingDistance` are the CK wiki table values; the
wiki's Scenes category also gives 150 units for the greeting distance
(<https://ck.uesp.net/wiki/Category:Scenes>).
