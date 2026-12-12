---
type: Subsystem
title: Dialogue runtime
description: Which topics a speaker offers and which response wins, the rejection trace,
  shared responses, said-state and reset times, what choosing a response does, result script
  fragments, and what is saved.
tags: [engine, dialogue, conditions, quests, papyrus, runtime-state]
---

# Dialogue runtime

The dialogue runtime decides which topics a speaker offers, which response wins inside each,
what choosing one does, and what a save keeps. The record side (`DIAL`, `INFO`, `VTYP`) is on
the [dialogue records](../formats/dialogue.md) page. The menu is on the
[dialogue menu](dialogue-menu.md) page. The camera and speaker focus are on the
[dialogue camera](dialogue-camera.md) page, and mouth movement on the
[lip sync](lip-sync.md) page.

The runtime sits beside the world state, not inside it, like the quest runtime. The world state
knows about keys, components, the change log, and snapshots, and nothing about records. The
runtime uses no AppKit and also builds into `OpenSkyCLI`.

## Selection rules

The owning quest's dialogue conditions come first. They are the `QUST` `CTDA` entries before
`NEXT` ([quest records](../formats/quest-records.md)), and they gate every response of every topic
the quest owns. They run with the same subject, target, and alias quest as a response's own
conditions. If they fail, every response of the topic is rejected with `conditionsFailed`, and
the rules below are not checked. Most of them name the speaker's voice type or faction.

1. The owning quest must be running. A `DIAL` names its quest in `QNAM`. All 15,037 `DIAL`
   records in `Skyrim.esm` name one, so this is the main filter. A topic with no quest is always
   available.
2. Only category 0 is a player choice. The category byte in `DIAL` `DATA` says what a topic is
   for. Scene, combat, detection, and the others are spoken by the systems that own them.
   `Skyrim.esm` has 6,535 player topics and 7,426 scene topics.
3. File order is selection order. Inside a topic, the `INFO` records are checked in the order
   the type 7 child group lists them. That is why the dialogue store keeps group order and does
   not sort. What a passing response does depends on its Random flag (0x2):
   - A passing response that is not Random wins at once, when no Random response passed
     before it.
   - A passing Random response is collected, and the walk goes on.
   - A passing response that is not Random, after one or more collected ones, ends the walk.
     It is not a candidate itself.
   - A passing response with Random End (0x20) ends the walk. It is collected when it is
     also Random.
   One of the collected responses is then picked, each with the same chance. Responses that
   fail their conditions do not join or end the run. The Creation Kit wiki says the response
   that ends the run is added to it (<https://ck.uesp.net/wiki/Topic_Info>); the game does
   not add it.
4. Say Once (0x4) is checked before the conditions. The game keeps one "said" mark per `INFO`,
   for all actors. So a Say Once line that one actor said is rejected for every other actor
   too.
5. The reset time is checked next. A response is skipped while it is inside its reset
   window. The game keeps the time in one store on the player, keyed by the `INFO` alone, so
   the wait holds for every speaker. A session with no clock does not hold a line back.
6. A forced speaker is checked with the conditions. `INFO` `ANAM` names the `NPC_` allowed to say
   the line. 223 of the 31,465 responses in `Skyrim.esm` have one. If the reference index has no
   record for the speaker, the check passes. It must not silence an actor for a reason that has
   nothing to do with the record.
7. Offered topics are sorted by `DIAL` `PNAM` priority, highest first. Ties go to the lower
   FormID. That tie-break is OpenSky's: the Creation Kit gives no order for equal priorities, and
   dictionary order would give the same world two different menus.

Each response is checked with the speaker as subject, the player as target, and the topic's
quest as the alias quest ([condition evaluation](conditions.md)).

Greetings use the same rules, but are found by `DIAL` `SNAM` subtype `HELO`, not by category,
because the player does not pick a greeting. `Skyrim.esm` has 297.

## Branches

A dialogue branch (`DLBR`) groups the topics of one conversation. The Creation Kit page
(<https://ck.uesp.net/wiki/Dialogue_Branch>) gives three flags: top-level (0x01), blocking
(0x02), and exclusive (0x04). The branch's starting topic (`SNAM`) is where the conversation
opens. OpenSky applies them like this:

1. A blocking branch whose quest runs and whose starting topic has a passing response for the
   speaker supplies the greeting. When that response links topics (a choice list), they are
   offered instead of the normal list. Without links, the starting topic is the only topic. When
   the response is a goodbye ("Force Goodbye"), the speaker says it and no menu opens. All other
   topics are rejected as blocked by that branch. When several answer, the branch of the quest with
   the highest priority wins, and ties go to the lower `DLBR` FormID. The tie-break is OpenSky's.
2. Otherwise, only the starting topics of top-level branches open a conversation. A topic that
   is not a branch entry is rejected as not a branch entry. Only a link (`TCLT`) from a chosen
   response reaches it.
3. When the speaker says a line of an exclusive branch, the speaker stays in that branch. The
   branch then acts as blocking for that speaker and goes before every other blocking branch.
   A line from any other branch takes the speaker out. An exclusive branch whose starting topic
   no longer passes is passed over, so the speaker is not stuck.
4. A topic that names no branch is offered. Every player topic in `Skyrim.esm` names one, so
   this only keeps plugins that leave `BNAM` out working.

`Skyrim.esm` has 3,061 branches: 2,116 top-level, 712 blocking, 203 with no flag, 16 blocking
and exclusive, 13 exclusive, and 1 top-level and exclusive.

### Talking again

Each speaker keeps the response its last conversation opened with, and two countdown timers that
run on game frame time in its AI update:

| Timer | Reset to | `Skyrim.esm` value | Used for |
| --- | --- | --- | --- |
| Exclusive | `fAIExclusiveGreetingTimer` | 2.5 s (program default 2) | A stored exclusive branch, or a greeting from a blocking or exclusive branch (`0x02`, `0x04`) |
| Greeting | `fAIGreetingTimer` | 5 s (program default 20) | Every other greeting: top-level or `HELO` |

Both timers are reset whenever a conversation the player starts does not resume. One force-greet
package case sets the greeting timer to `fAIForceGreetingTimer` (3) instead. Goodbye does not clear
the stored response.

When the player talks to the speaker, the greeting is first picked the normal way, with its
conditions. The conversation resumes only when that pick is the stored response and its timer is
above 0. On the exclusive timer, a response with flag `0x40` never resumes. On a resume the line is
not said again: the menu opens at once on that response's topic, and the topic list is built as
usual, so the response's links show. A goodbye response builds no topic list.

Example: a guard's blocking line opens a choice and the player leaves. Talking to the guard 2 s
later opens the same choice at once; after 2.5 s the guard greets again.

Which branch a speaker is in is a world-state component, `dialogueBranch`, keyed by the
speaker. Only an exclusive branch is stored, and a save keeps it in the `DLBS` chunk
([world chunks](../formats/opensky-save-world-chunks.md)).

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

## Shared responses

"Share Response Data From Info: Select a SharedInfo ID to acquire the response lines from that
Info." (<https://ck.uesp.net/wiki/Topic_Info>.) An `INFO` with a `DNAM` says the responses of the
`INFO` it names: their text, and their voice files, which are named after that target `INFO`
and its topic. Its own conditions, flags, result scripts, and topic links still apply. The
target can share again; the chain stops at a missing `INFO` or a loop. Said-state stays on the
`INFO` that was chosen, not on the target.

Observed in `Skyrim.esm`: 3,411 `INFO` records have a `DNAM`, and none has responses of its own.
Every target is in a miscellaneous-category topic with subtype `IDAT`, and none shares again.
Of the 3,901 voice file names built from the targets, 3,894 exist in the archives for at least
one voice type.

## Said-state

Said-state is a world state component, keyed by the `INFO` record's session-stable
`ReferenceKey`, the same way quest state is keyed by the `QUST`. It holds a said count and the
`GameDaysPassed` day each speaker last said the response.

Say Once and the reset time count for every speaker, as selection rules 4 and 5 say. A Skyrim
save stores one said flag per `INFO` change form, which fits. OpenSky still stores the day per
speaker, and reads the latest one.

### Do all before repeating

A topic with the "do all before repeating" flag (`DIAL` `DATA` byte 0) plays its Random
responses in rounds. Each collected response that was already said in this round is set aside,
and the pick is made among the rest. When every collected response was said, the marks are
cleared and all of them are candidates again. The flag does not change responses that are not
Random. On the install 33 topics set it: 28 scene topics and 5 custom topics, such as
`CWSoldierCheerTopic`.

```mermaid
flowchart TD
    A[Collected Random responses] --> B{Any not said<br/>in this round?}
    B -- yes --> C[Pick among those]
    B -- no --> D[Clear the round marks] --> E[Pick among all]
    C --> F[Mark the picked response when it is said]
    E --> F
```

OpenSky does not save the round marks, so a load starts a new round. Whether the game saves
them is not known.

Where the conversation is inside a branch is not stored. `Skyrim.esm` has zero `INFO` records with a
`PNAM` previous-info link, and 4,294 with `TCLT` topic links. So the next lines depend only on
the chosen response and said-state. There is no cursor to save.

## Choosing a response

Choosing does three things, in this order:

1. It writes said-state first, so a result script that selects again sees its own line as said.
2. It sends the result script fragments, begin before end.
3. It selects the follow-up topics from the response's `TCLT` links, with the same rules as the
   offered list.

Step 3 runs after the fragments are queued, not after they run. Script events go through one
queue on a later tick. So a dialogue branch that depends on a stage its own result just set sees
the world before the result. The quest page describes the same gap for `SetStage`.

The result also carries the goodbye flag ("this response ends the conversation") and a count of
fragments nothing ran. So a declared fragment that did not run shows as a number, not silence.

## Pacing in the menu

The menu moves on when the speaker's speech timer runs out: the audio length plus
`fGameplayVoiceFilePadding`, counted from when the voice file loaded. It does not wait for the
audio to end. Each response of a line waits again for `fSpeechDelay` plus its lip lead before its
audio starts. Closing the menu, or picking a topic while the speaker talks, cuts the voice at once
([lip sync](lip-sync.md#what-stops-a-line)). A plain skip in the middle of a topic cuts a talking
speaker's voice the same way, and the cut moves the menu on. A skip on the last response leaves
the voice playing.

## Response flags after the line

Topic Info gives two more flags that act when a response ends:

- Invisible Continue: "When this Info is finished, the next Info will begin automatically; no
  player prompt will be displayed." The menu says the first passing linked response at once.
- Walk Away: "If the player backs out of this Info's Choice List, the Walk Away Topic will be
  spoken as dialogue ends." The topic is `INFO` `TWAT`. Walk Away Invisible in Menu keeps it off
  the choice list. The line is voiced and subtitled outside the menu after it closes.

A response with neither flag and no topic links returns to the speaker's topic list, selected
again. When nothing in it passes, the conversation ends. The Creation Kit's dialogue tutorial says
a response without the Goodbye flag needs none when the speaker has "nothing else to say when he's
done here" (<https://ck.uesp.net/wiki/Bethesda_Tutorial_Dialogue>).

More response flags (`INFO` `ENAM`):

| Bit | Effect |
| --- | --- |
| `0x10` | Refusal: the response is not marked as said, and its entry carries a refusal mark |
| `0x200` | Force subtitle: the line skips the subtitle distance test ([dialogue menu](dialogue-menu.md#subtitles)) |
| `0x400` | Can move while greeting: without it, the speaker stops moving when a greeting starts |
| `0x800` | No lip file: the line plays with no lip-sync data |
| `0x2000` | Audio output override: the voice plays through the `INFO`'s own output model |

No reader of `0x1000` (requires post-processing) is known.

OpenSky does not keep the refusal mark, because nothing it runs reads one. A refusal is
only left unsaid, so it stays on offer.

## Favour lines

The Favors tab topics (category 4: `SHOW`, `AGRE`, `REFU`, `MREF`, `FEXT`) "play in response to
specific Follower Command events" (<https://ck.uesp.net/wiki/Favors_Tab>). The follower commands
themselves (`DialogueFollowerFollowTopic`, `DialogueFollowerWaitTopic`, the favour-state topic
"I need you to do something") are ordinary player topics of `DialogueFollower` in `Skyrim.esm`.
Their result scripts call `SetDoingFavor`. When that call changes an actor's favour state, the
actor says its `SHOW` line on entry and its `FEXT` line on exit. Entry starts command mode, where
the follower says `AGRE`, `REFU`, or `MREF` for the target the player picks
([Follower commands](follower-commands.md)). For furniture it says `MREF` when the use would be
trespass and the furniture has a bed marker, and `REFU` when it lacks the furniture's `KNAM`
keyword or no marker is free. It says the line to the player, and command mode stays on.

## Result scripts

A dialogue result is a Papyrus fragment, not a record field. The Creation Kit compiles the two
result boxes of a response into one script named `TIF_<editorID>_<formID>`. In shipped data it is
usually `TIF__<formID>`, with two underscores, because most `INFO` records have no editor ID. The
`VMAD` tail says which function belongs to which box ([VMAD](../formats/vmad.md)).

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

## Condition functions

Three functions came from the measured demand list. Indices are stored numbers. The Creation Kit
adds 4096.

| Stored | Creation Kit | Name | Conditions in `Skyrim.esm` `INFO` records |
| --- | --- | --- | ---: |
| 426 | 4522 | `GetIsVoiceType` | 6,324 |
| 566 | 4662 | `GetIsAliasRef` | 5,320 |
| 249 | 4345 | `IsInDialogueWithPlayer` | 428 |

`GetIsVoiceType` reads an actor's `VTCK`. The parameter may also be a form list of voice types
([GetIsVoiceType](https://ck.uesp.net/wiki/GetIsVoiceType)); most quest dialogue conditions name
one. An actor with no resolved voice type fails with a reason, instead of a false "no match".
`IsInDialogueWithPlayer` reads who the player talks to. Nobody talking is a real 0. Every
condition context the session builds carries both facts: the voice type of each loaded actor
after template inheritance, and the speaker from the moment the conversation opens.
`GetIsAliasRef` compares the run-on reference with the filled alias table of the alias quest.

The faction functions that guard and vendor lines depend on are on the
[condition evaluation](conditions.md) page.

## Saving

Said-state is saved in its own `DLGS` chunk, not inside `RDLT`, and the speaker days in a
`DLGT` chunk beside it. A component kind inside `RDLT` is
versioned by the format version, so an older build would refuse the whole file instead of
loading the rest. A session where nobody spoke writes no chunk
([save chunks](../formats/opensky-save-actor-chunks.md)).

An entry is a key plus a `UInt32` count. The starting state is never written, and an entry that
decodes as 0 is dropped. So a loaded world compares equal to the saved one.

## Speech timers

The lines an NPC says on its own, and the settings that hold them back, are in [speech
timers](dialogue-speech-timers.md).

## Dialogue views

Topics are scoped by branch, not by dialogue view (`DLVW`): "Dialogue Views do not have any
in-game functional effect" ([Dialogue Views Tab](https://ck.uesp.net/wiki/Dialogue_Views_Tab)).
The game keeps no `DLVW` record at runtime: it skips them when it loads plugins. So a dialogue
view changes no topic, line, or branch, and OpenSky reads none.

## Not done yet

- The greeting and idle line timers are shared by all NPCs, not kept per NPC, and idle lines do
  not check `PKDT` interrupt flag 0x80.
- Scene topics are spoken only by the [scene runtime](scenes.md).
- A topic row shows the chosen `INFO`'s own prompt (`RNAM`), and the shared target's prompt only
  when the `INFO` has none. No source says which the game shows.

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
