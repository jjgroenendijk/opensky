---
type: Game Behaviour
title: Dialogue rules
description: Which topics a speaker offers and which response wins, branches, talking again, shared responses, do all before repeating, response flags, favour lines, and result scripts.
tags: [game, dialogue, conditions, quests, papyrus]
---

# Dialogue rules

This page gives the rules for which topics a speaker offers, which response wins inside each,
and what choosing one does. The record side (`DIAL`, `INFO`, `VTYP`) is on
the [dialogue records](../formats/dialogue.md) page. The menu is on the
[dialogue menu](../ui/dialogue-menu.md) page. The camera is on the
[dialogue camera](../camera/dialogue.md) page, and mouth movement on the
[lip sync](../animation/lip-sync.md) page.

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
   the type 7 child group lists them. What a passing response does depends on its Random flag (0x2):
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
   the wait holds for every speaker.
6. A forced speaker is checked with the conditions. `INFO` `ANAM` names the `NPC_` allowed to say
   the line. 223 of the 31,465 responses in `Skyrim.esm` have one.
7. Offered topics are sorted by `DIAL` `PNAM` priority, highest first. The Creation Kit gives no
   order for equal priorities.

Each response is checked with the speaker as subject, the player as target, and the topic's
quest as the alias quest ([condition evaluation](../scripting/conditions.md)).

Greetings use the same rules, but are found by `DIAL` `SNAM` subtype `HELO`, not by category,
because the player does not pick a greeting. `Skyrim.esm` has 297.

## Branches

A dialogue branch (`DLBR`) groups the topics of one conversation. The Creation Kit page
(<https://ck.uesp.net/wiki/Dialogue_Branch>) gives three flags: top-level (0x01), blocking
(0x02), and exclusive (0x04). The branch's starting topic (`SNAM`) is where the conversation
opens. The game applies them like this:

1. A blocking branch whose quest runs and whose starting topic has a passing response for the
   speaker supplies the greeting. When that response links topics (a choice list), they are
   offered instead of the normal list. Without links, the starting topic is the only topic. When
   the response is a goodbye ("Force Goodbye"), the speaker says it and no menu opens. All other
   topics are rejected as blocked by that branch. When several answer, the branch of the quest with
   the highest priority wins.
2. Otherwise, only the starting topics of top-level branches open a conversation. A topic that
   is not a branch entry is rejected as not a branch entry. Only a link (`TCLT`) from a chosen
   response reaches it.
3. When the speaker says a line of an exclusive branch, the speaker stays in that branch. The
   branch then acts as blocking for that speaker and goes before every other blocking branch.
   Only a line in the conversation menu does this. A comment or a hello outside the menu changes
   nothing. The branch stays after the conversation ends, and is in the save.
   - A menu line of a topic in no exclusive branch takes the speaker out. It does not when a
     blocking branch offered its topic in that conversation. Then the speaker leaves when the
     choices are built again, or when the conversation ends. A line of an exclusive branch after
     that offer keeps the speaker in.
   - When the starting topic has no passing response, the greeting is empty. The blocking topics and
     the hello are not tried. What a conversation that the player opens then does is not known.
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

Both timers are reset whenever a conversation the player starts does not resume. A conversation that
a package's [force greet](../ai/force-greet-procedure.md) opens sets both in the same way. A forced
topic with no response whose conditions pass gives the speaker's normal greeting. A goodbye and a
walk-away line set the greeting timer too. Goodbye does not clear the stored response.

When the player talks to the speaker, the greeting is first picked the normal way, with its
conditions. The conversation resumes only when that pick is the stored response and its timer is
above 0. On the exclusive timer, a response with flag `0x40` never resumes. On a resume the line is
not said again: the menu opens at once on that response's topic, and the topic list is built as
usual, so the response's links show. A goodbye response builds no topic list.

Example: a guard's blocking line opens a choice and the player leaves. Talking to the guard 2 s
later opens the same choice at once; after 2.5 s the guard greets again.

## Shared responses

"Share Response Data From Info: Select a SharedInfo ID to acquire the response lines from that
Info." (<https://ck.uesp.net/wiki/Topic_Info>.) An `INFO` with a `DNAM` says the responses of the
`INFO` it names: their text, and their voice files, which are named after that target `INFO`
and its topic. Its own conditions, flags, result scripts, and topic links still apply. The
target can share again; the chain stops at a missing `INFO` or a loop. Said-state stays on the
`INFO` that was chosen, not on the target.

In `Skyrim.esm`, 3,411 `INFO` records have a `DNAM`, and none has responses of its own.
Every target is in a miscellaneous-category topic with subtype `IDAT`, and none shares again.
Of the 3,901 voice file names built from the targets, 3,894 exist in the archives for at least
one voice type.

### Do all before repeating

A topic with the "do all before repeating" flag (`DIAL` `DATA` byte 0) plays its Random responses in
rounds. Each collected response that is already marked in this round is set aside, and the pick is
made among the rest. When every collected response is marked, their marks are cleared and all of
them are candidates again. The flag does not change responses that are not Random. On the install 33
topics set it: 28 scene topics and 5 custom topics, such as `CWSoldierCheerTopic`.

```mermaid
flowchart TD
    A[Collected Random responses] --> B{Any not said<br/>in this round?}
    B -- yes --> C[Pick among those]
    B -- no --> D[Clear the round marks] --> E[Pick among all]
    C --> F[In the menu: mark the picked response,<br/>before its line is said]
    E --> F
```

- There is one mark per response, and all speakers share it.
- Only the dialogue menu sets a mark, when it picks the response and before the line is said. This
  covers the player's row, the greeting, and the follow-up lines.
- Scenes, hellos, combat lines, and a script's `Say` read the marks but never set one. There a topic
  with the flag works like a normal random topic, and a line can come twice. So the 28 scene topics
  get no rounds.
- The marks live in memory only, and a save does not hold them. Only the "said" mark is saved. A
  load in the same session does not clear the marks, so the round goes on. After a restart of the
  game the round starts again.
- A quest that stops frees its responses, and its topics start a new round when it starts again.
  - It frees them only when the player is in no conversation with a line of the quest, no actor at
    the High level says one, and the quest has no waiting events. Until then the game tries again
    later. A quest that starts again before that keeps its round.
  - A quest with "Start Game Enabled" and the topics of one special subtype, number 90, are never
    freed, so their rounds go on.
- A response record whose flags hold the bit `0x8000` starts as marked.

Where the conversation is inside a branch is not stored. `Skyrim.esm` has zero `INFO` records with a
`PNAM` previous-info link, and 4,294 with `TCLT` topic links. So the next lines depend only on
the chosen response and said-state. There is no cursor to save.

## Response flags after the line

Topic Info gives two more flags that act when a response ends:

- Invisible Continue: "When this Info is finished, the next Info will begin automatically; no
  player prompt will be displayed." The menu says the first passing linked response as soon as the
  end script of this one [has finished](response-scripts.md#invisible-continue).
- Walk Away: "If the player backs out of this Info's Choice List, the Walk Away Topic will be
  spoken as dialogue ends." The topic is `INFO` `TWAT`. Walk Away Invisible in Menu keeps it off
  the choice list. The line is voiced and subtitled outside the menu after it closes. It cuts the
  voice that still plays. Without a walk-away topic the speaker says a `GBYE` line instead, when one
  passes ([when the menu closes](mode.md#when-the-menu-closes)).

A response with neither flag and no topic links returns to the speaker's topic list, selected
again. When nothing in it passes, the conversation ends. The Creation Kit's dialogue tutorial says
a response without the Goodbye flag needs none when the speaker has "nothing else to say when he's
done here" (<https://ck.uesp.net/wiki/Bethesda_Tutorial_Dialogue>).

More response flags (`INFO` `ENAM`):

| Bit | Effect |
| --- | --- |
| `0x10` | Refusal: the response is never marked as said ([below](#a-refusal)) |
| `0x200` | Force subtitle: the line skips the subtitle distance test ([dialogue menu](../ui/dialogue-menu.md#subtitles)) |
| `0x400` | Can move while greeting: without it, the speaker stops moving when a greeting starts |
| `0x800` | No lip file: the line plays with no lip-sync data |
| `0x2000` | Audio output override: the voice plays through the `INFO`'s own output model |

No reader of `0x1000` (requires post-processing) is known.

### A refusal

A response with flag `0x10` never gets its "said" mark. So its row in the menu always looks new, and
Say Once never uses it up. The menu row also carries a copy of the flag, a refusal mark. It is made
with the row and goes away with it, it is not saved, and nothing that runs reads it. So that mark
has no effect.

## Favour lines

The Favors tab topics (category 4: `SHOW`, `AGRE`, `REFU`, `MREF`, `FEXT`) "play in response to
specific Follower Command events" (<https://ck.uesp.net/wiki/Favors_Tab>). The follower commands
themselves (`DialogueFollowerFollowTopic`, `DialogueFollowerWaitTopic`, the favour-state topic "I
need you to do something") are ordinary player topics of `DialogueFollower` in `Skyrim.esm`. Their
result scripts call `SetDoingFavor`. When that call changes an actor's favour state, the actor says
its `SHOW` line on entry and its `FEXT` line on exit. Entry starts command mode, where the follower
says `AGRE`, `REFU`, or `MREF` for the target the player picks ([Follower
commands](../ai/follower-commands.md)). For furniture it says `MREF` when the use would be trespass
and the furniture has a bed marker, and `REFU` when it lacks the furniture's `KNAM` keyword or no
marker is free. It says the line to the player, and command mode stays on.

## Result scripts

A dialogue result is a Papyrus fragment, not a record field. The Creation Kit compiles the two
result boxes of a response into one script named `TIF_<editorID>_<formID>`. In shipped data it is
usually `TIF__<formID>`, with two underscores, because most `INFO` records have no editor ID. The
`VMAD` tail says which function belongs to which box ([VMAD](../formats/vmad.md)).

The begin script runs when the line is chosen, and the end script after its last part. The menu
waits for the end script before it shows the next topics. The response is marked as said at both
moments ([scripts of a response](response-scripts.md)).

## Condition functions

Indices are stored numbers. The Creation Kit
adds 4096.

| Stored | Creation Kit | Name | Conditions in `Skyrim.esm` `INFO` records |
| --- | --- | --- | ---: |
| 426 | 4522 | `GetIsVoiceType` | 6,324 |
| 566 | 4662 | `GetIsAliasRef` | 5,320 |
| 249 | 4345 | `IsInDialogueWithPlayer` | 428 |

### GetIsVoiceType

`GetIsVoiceType` compares the voice type of the run-on reference with the parameter. An actor has
the voice of its record, after its template, else the voice of its race
([race voices](../formats/actors.md#other-race-fields-in-the-game)). A talking activator has the
voice of its own record. The parameter may also be a form list of voice types, and most quest
dialogue conditions name one. Forms that a script added to the list count too. A list inside the
list is not opened.

The answer is 0 for a reference with no voice type, for a null parameter, and for a parameter of
another type.

### The other two

`IsInDialogueWithPlayer` reads who the player talks to. Nobody talking is a real 0.

`GetIsAliasRef` compares the run-on reference with the filled alias table of the alias quest.

The faction functions that guard and vendor lines depend on are on the
[condition evaluation](../scripting/conditions.md) page.

## Dialogue views

Topics are scoped by branch, not by dialogue view (`DLVW`): "Dialogue Views do not have any
in-game functional effect" ([Dialogue Views Tab](https://ck.uesp.net/wiki/Dialogue_Views_Tab)).

The game keeps no `DLVW` record at runtime: it skips them when it loads plugins. So a dialogue view
changes no topic, line, or branch.
