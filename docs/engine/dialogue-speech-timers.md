---
type: Subsystem
title: Speech timers
description: The game settings that hold back the lines an NPC says on its own, outside a
  conversation, and how OpenSky applies them.
tags: [engine, dialogue, timers]
---

# Speech timers

Some lines an NPC says on its own, outside a conversation. Game settings from the install hold
them back. The CK wiki "Category:Settings" (<https://ck.uesp.net/wiki/Category:Settings>)
describes the first three; how the others apply is OpenSky's reading of their names.

| Setting | Install | Use |
| --- | --- | --- |
| `fGameplayVoiceFilePadding` | 0.5 s | "seconds of silence that Skyrim inserts between consecutive voice lines": added to every line's length, with or without a voice file. The wiki lists 0.25, the engine default; `Skyrim.esm` sets 0.5 |
| `fAIForceGreetingTimer` | 3 s | "Time until an NPC can initialize a force greeting again": a package's force greet waits this long per speaker |
| `fAIGreetingTimer` | 5 s | "Time until an NPC can greet again": one speaker's next hello (`HELO`) |
| `fAIExclusiveGreetingTimer` | 2.5 s | After any hello, no other NPC greets for this long |
| `fAIMinGreetingDistance` | 150 | A hello needs the player this close. Not in `Skyrim.esm`; the wiki value |
| `fCombatDialogueAttackMinElapsedTime`, `...Max...` | 5 s, 10 s | After an attack or hit line, the speaker's next one of that kind waits a seeded time in this window |
| `fCombatDialogueTauntMinElapsedTime`, `...Max...` | 10 s, 30 s | The same window for taunts (`TAUT`) |
| `fCombatSpeakAttackChance` | 0.01 | The chance an NPC's landed blow speaks an `ATCK` line |
| `fCombatSpeakHitChance` | 0.01 | The chance an NPC hit by a blow speaks a `HIT_` line |
| `fCombatSpeakHitThreshold` | 0.01 | A blow or arrow speaks a hit line only when its damage is at least this share of the target's maximum health. A spell hit carries no damage, so it always may |
| `fCombatSpeakTauntChance` | 0.01 | Read as a chance per 1/60 s, so a fighter taunts about once every 1.7 s of open window. Not in `Skyrim.esm`; the wiki value |
| `fIdleChatterCommentTimer`, `...Max` | 10 s, 20 s | After one NPC near the player says an idle line (`IDLE`), every NPC waits a seeded time in this window |
| `fCommentOnPlayerActionsTimer` | 20 s | After a comment on the player, no NPC comments on the same kind of act for this long |
| `fCommentOnPlayerKnockingThings` | 40 s | The same, for the player pushing a loose object (`KNOO`) |
| `fBumpReactionSmallWaitTimer` | 3 s | One speaker's next bump line (`ACAC`); the bump rule is in [bump reactions](bump-reactions.md) |
| `fSpeechDelay` | 0.1 s | A line said outside a conversation starts this long after it is chosen |
| `fSubtitleSpeechDelay` | 8 s (1.5 s program default) | The length of a line said by a reference that is not an actor and whose response has no voice path; also the fallback when speech fails. No code reads `fDialogSpeechDelaySeconds` |
| `fGameplayVoiceFilePadding` | 0.5 s (0.25 s program default) | Added to a voiced line's sound length. Also added to a silent line |
| `fAIDefaultSpeechMult` | 0.15 s (0.05 s program default) | Per character of response text, for a line with no voice length, plus the padding, with no lower or upper limit. With no response, 20 characters: 3.5 s |
| `fRandomSceneAgainMinTime`, `...MaxTime` | 10 s, 30 s | One global gap between conversation scenes that the actor dialogue event starts. It has no link to "Repeat while true" ([scenes](scenes.md)) |
| `fAIWalkAwayTimerForConversation` | 2 s | Such a conversation scene waits this long after its last phase before it ends. Nothing else reads it |

A non-actor `Say` lasts its sound length plus the padding, and a result of 0 or less becomes 2 s. A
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

A line is picked from the topics of its `DIAL` subtype, as the speaker's conditions allow. The clock
is the scene clock: game seconds over the timescale.

Who speaks:

- A hello comes from the nearest NPC that detects the player with a line of sight inside the
  greeting distance, is not fighting, sleeping, in a scene, or in the conversation, and whose
  package allows hellos (`PKDT` interrupt flag 0x01). It looks at the player. In the game each NPC
  has its own greeting timer: after a hello it waits `fAIGreetingTimer`, and no NPC greets for
  `fAIExclusiveGreetingTimer`. Any line an NPC says to a target also restarts its own greeting
  timer.
- An idle line comes from a free NPC within 1000 units of the player. An NPC says idle lines
  only when its package has `PKDT` interrupt flag 0x80, it is not watching a fight, and no
  dialogue is active. Each NPC has its own idle line timer in the
  `fIdleChatterCommentTimer` window, and the line has no target. Each pass, one such
  NPC, picked by the seeded random source, looks for a line, so a crowd costs no more frame
  time than one NPC. The distance is OpenSky's; no setting names it. An NPC that finds no line
  waits the same seeded idle-line time before it looks again; that wait is OpenSky's choice.
  No hello and no idle line plays while the player is in a conversation.
- A taunt comes from any fighting NPC that is free, with no head turn.
- A comment on the player comes from the nearest free NPC within
  `fAIInDialogueModeWithPlayerDistance` (500 units) that detects the player. The CK wiki calls it
  the "Maximum Distance from which NPCs will talk to the player". The acts that start one: a shout
  (`PCSH`), a melee swing out of combat (`SWMW`), a bow
  shot out of combat (`FIWE`), and pushing a loose object (`KNOO`).

The ambient pass runs every 15 frames. A line chosen while the delay of `fSpeechDelay` runs is
queued; the queue is not saved.
