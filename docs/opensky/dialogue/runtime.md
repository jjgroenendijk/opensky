---
type: Subsystem
title: Dialogue runtime
description: How OpenSky selects topics and responses, keeps said-state, chooses a response, paces the menu, and what a save keeps.
tags: [engine, dialogue, conditions, quests, papyrus, runtime-state]
---

# Dialogue runtime

The game's rules are on [the Skyrim page](../../skyrim/dialogue/runtime.md).

The dialogue runtime decides which topics a speaker offers, which response wins inside each,
what choosing one does, and what a save keeps.

The runtime sits beside the world state, not inside it, like the quest runtime. The world state
knows about keys, components, the change log, and snapshots, and nothing about records. The
runtime uses no AppKit and also builds into `OpenSkyCLI`.

## Selection rules

The dialogue store keeps group order and does not sort, because file order is selection order. A
session with no clock does not hold a line back for its reset time. If the reference index has no
record for a forced speaker, the check passes. It must not silence an actor for a reason that has
nothing to do with the record.

Ties between topics of equal priority go to the lower FormID. That tie-break is OpenSky's: the
Creation Kit gives no order for equal priorities, and dictionary order would give the same world two
different menus.

When several blocking branches answer, ties go to the lower `DLBR` FormID. The tie-break is
OpenSky's.

Which branch a speaker is in is a world-state component, `dialogueBranch`, keyed by the
speaker. Only an exclusive branch is stored, and a save keeps it in the `DLBS` chunk
([world chunks](../formats/save-world-chunks.md)). Whether a blocking branch made an offer belongs to
the open conversation, so it is not in a save.

A conversation that the player opens tries the blocking branches and the hello after an exclusive
branch without a passing response. The game's behaviour there is not known.

## The trace

A selection returns the offered topics, the topics that offered nothing, and the condition
tally. Each topic has one trace line per response, with the condition result and one of five
reasons:

| Reason | Meaning |
| --- | --- |
| `questNotRunning` | The topic's quest is not running, so no response was checked |
| `alreadySaid` | Say-once, and already used |
| `waitingForReset` | The speaker said it fewer game hours ago than its reset time |
| `conditionsFailed` | The conditions were false, the quest's dialogue conditions were false, or `ANAM` named another speaker |
| `notReached` | An earlier response in file order already won |
| `lostRandomPick` | It passed and joined a Random stack, and another response was picked |

Nothing stops early. Every topic is checked even after several have won. The question "why is
this line not offered?" needs exactly the topics a shortcut would skip.

## Said-state

Said-state is a world state component, keyed by the `INFO` record's session-stable
`ReferenceKey`, the same way quest state is keyed by the `QUST`. It holds a said count and the
`GameDaysPassed` day each speaker last said the response.

Say Once and the reset time count for every speaker, as selection rules 4 and 5 say. A Skyrim
save stores one said flag per `INFO` change form, which fits. OpenSky still stores the day per
speaker, and reads the latest one.

The marks of "do all before repeating" are not part of it. `DialogueCoordinator` holds them in
`DialogueRounds` for as long as the session runs, so a load keeps them and a save has none. Only
`chooseInMenu` sets one.

## Choosing a response

The menu says a response in two halves ([the
rules](../../skyrim/dialogue/response-scripts.md)):

1. `choose` writes said-state, so a script that selects again sees its own line as said. Then it
   sends the begin script.
2. After the last part `waitsForEndScript` writes the time again and sends the end script, once. The
   menu asks it each frame and does nothing else until the script is over.
3. `finishResponse` selects the topics of the response's `TCLT` links, or else the general list. A
   stage that the end script set counts in their conditions.

When the menu closes while the voice goes on, the coordinator keeps the response. `lineEnded` or
`voiceCut` then sends its end script.

The result also carries the goodbye flag ("this response ends the conversation") and a count of
fragments nothing ran. So a declared fragment that did not run shows as a number, not silence.

## Scripts outside the menu

A line outside the menu is recorded with `pick`, which sends no script. `StorySceneLinesAdapter`
follows the line in `OutsideLines`. The audio layer reports a `SpokenLineEvent` for each part that
starts, and for the end, a cut, or a file that does not play. Without a sound the parts run by the
length of their text. Each frame the adapter looks for speakers that died or were unloaded, and cuts
their lines. `choose` runs both scripts at once, for lines that nobody hears.

## Pacing in the menu

The menu moves on when the speaker's speech timer runs out: the audio length plus
`fGameplayVoiceFilePadding`, counted from when the voice file loaded. It does not wait for the audio
to end. Each response of a line waits again for `fSpeechDelay` plus its lip lead before its audio
starts. Closing the menu, or picking a topic while the speaker talks, cuts the voice at once ([lip
sync](../../skyrim/animation/lip-sync.md#what-stops-a-line)). A plain skip in the middle of a topic
cuts a talking speaker's voice the same way, and the cut moves the menu on. A skip on the last
response leaves the voice playing.

Dispatch follows quest stage fragments:

- The instance key is the `INFO` `ReferenceKey` plus the script name. An `INFO` is in no cell,
  like a `QUST`, so persistence, `OnInit`, and timers work unchanged.
- The script attaches when a response is chosen, not before. A vanilla load order has 7,661
  result scripts, and a session speaks only a few lines.
- Nothing retires the instance. A quest has `Stop`. A response has nothing like it.
- The generated script usually also appears in the response's main `VMAD` list, with its
  properties filled. That entry is used first, and the bare name is the fallback. It is what lets
  a fragment reach the quest it advances.

A result that sets a quest stage follows the path the Creation Kit wrote: the `TIF_` script calls
`SetStage` on a `Quest`, which is the native that calls the quest runtime. The dialogue layer
knows nothing about stages, so it inherits the stage rules.

Every condition context the session builds carries both facts: the voice type of each loaded actor
after template inheritance, and the speaker from the moment the conversation opens.

## Saving

Said-state is saved in its own `DLGS` chunk, not inside `RDLT`, and the speaker days in a
`DLGT` chunk beside it. A component kind inside `RDLT` is
versioned by the format version, so an older build would refuse the whole file instead of
loading the rest. A session where nobody spoke writes no chunk
([save chunks](../formats/save-actor-chunks.md)).

An entry is a key plus a `UInt32` count. The starting state is never written, and an entry that
decodes as 0 is dropped. So a loaded world compares equal to the saved one.

## Speech timers

The lines an NPC says on its own, and the settings that hold them back, are in [speech
timers](speech-timers.md).

OpenSky reads no `DLVW` record.

Scene topics are spoken only by the [scene runtime](scenes.md).

## Measured coverage

Selecting for Sybille Stentor, with only the quests that start enabled, and with branch scoping.
Delphine, who is named by more player-facing `INFO` conditions than any other NPC, is offered
nothing in that state: her quests' dialogue conditions name the Thalmor and Vigilant factions and
voice types she does not have. Most topics are rejected as not a branch entry without their
conditions being evaluated:

| Measure | Value |
| --- | ---: |
| Topics offered | 4 |
| Conditions evaluated | 5,371 |
| Conditions that could not be answered | 2,886 |

Every function the selection meets is registered. The unanswered conditions read seams the test
context does not supply, such as packages and scenes. The full table goes to
`.logs/dialogue-selection/<stamp>/`.

All 7,661 `INFO` fragment tails in the five masters decode, with 8,009 result script fragments,
no record failures, and no bytes left over.
