---
type: Game Behaviour
title: Random conversations and NPC social events
description: How NPCs decide to talk to each other, and greet each other, which sends the ADIA and AHEL story events, and how the pair walks together.
tags: [engine, ai, dialogue, story-manager]
---

# Random conversations and NPC social events

NPCs in the game talk to each other, say hello in passing, and react to [a fight or a dead
body](watching-and-bodies.md). Talking, hellos, and bodies each send a
[story-manager](../quests/story-manager.md) event, and vanilla quests start from them: `ADIA`
(actor dialogue), `AHEL` (actor hello), and `DEAD` (dead body). The quest then plays the
conversation as a [scene](scenes.md) or a line. The game itself says nothing between two NPCs: with
no quest to answer `ADIA`, no line plays.

Sources: the Creation Kit pages "Scene" (section "Controlling Random Conversations"),
"Actor Dialogue Event", "Actor Hello Event", and "Package" (the interrupt flags).

## Package interrupt flags

An actor's current package decides what it may do. The package `PKDT` interrupt flags:

| Flag | Meaning |
| --- | --- |
| 0x01 | Hellos to the player ([dialogue](speech-timers.md)) |
| 0x02 | Random conversations, and hellos in passing |
| 0x04 | Observe combat behaviour |
| 0x08 | Greet corpse behaviour |
| 0x80 | Idle chatter ([dialogue](speech-timers.md)) |

An actor with no package takes part in nothing. A sandbox package whose "Allow Conversation"
option is on sets flag 0x02 on the running package when the procedure starts. A commanded follower
follows the flags of the package it runs, like any other actor.

For a speaker that runs a sandbox, the sandbox place takes the place of the social radius. The
partner must be in the same interior cell or worldspace, within the package radius of the place's
centre across, and within the package radius of it in height. Both limits are at least 100. The one
across is at least 150 when the centre is furniture, and at least 50 when it is a plain marker or a
heading marker. Only the speaker's place counts, and the distance between the two actors does not.
Example: in a sandbox with radius 1000, two actors 1800 units apart can talk when both stand inside
the place.

## Settings

| Setting | `Skyrim.esm` | Meaning |
| --- | --- | --- |
| `fAISocialTimerForConversationsMin` | 10 | Shortest wait between tries, seconds |
| `fAISocialTimerForConversationsMax` | 30 | Longest wait between tries, seconds |
| `fAISocialRadiusToTriggerConversation` | 500 | Furthest partner, exterior |
| `fAISocialRadiusToTriggerConversationInterior` | 500 | Furthest partner, interior |
| `iAISocialDistanceToTriggerEvent` | 200 | How close a scene's pair must be before the talk starts |
| `fAISocialchanceForConversation` | 10 | Percent chance that a watcher of a fight comments |
| `fAISpectatorRememberThreatTimer` | 5 | Seconds a watcher remembers a threat |

`fAISocialchanceForConversationInterior` is in `Skyrim.esm` but the game never reads it. A random
conversation has no chance roll.

The game also has values that are not in `Skyrim.esm`:

| Value | Meaning |
| --- | --- |
| 3000 units | Both actors of a conversation must be this close to the player |
| 120 s | How often an actor forgets its recent partners |
| 20 s | How long `DialogueActivate` waits for a quest to answer its `ADIA` |
| 170 units | How close the speaker walks before the talk starts |
| 384 units | Added to the partner's radius for the walk's target place |
| 500 units | The scene's trigger distance when the speaker sees the partner, or both sit or sleep |
| 400 units | How far an actor reacts to a body |
| 20 s | The timer of a body that an actor reacted to ([finding a body](watching-and-bodies.md#finding-a-body-dead)) |
| 2000 units | A watcher of a fight stops watching at this distance from the fight's centre |
| 100 units | How close the finder of a body walks to it |
| 20 s | Shortest time between two comments of one watcher |

## Random conversations (`ADIA`)

The check runs each frame for each actor in high process (the actors near the player that get
full AI). One actor's check:

```mermaid
flowchart TD
    A["Speaker: not the player, not in a scene,<br/>not fighting, within 3000 of the player"] --> B{"Package flag 0x02?<br/>Not in a conversation?"}
    B -- yes --> C{"Social timer at or below 0?"}
    C -- yes --> D["Walk the high-process actors<br/>in order, take the first valid partner"]
    D --> E{"Partner found?"}
    E -- yes --> F["Fire ADIA, mark both in conversation,<br/>add each to the other's recent list"]
    E -- no --> G["Try again in the next check:<br/>the timer stays at or below 0"]
    F --> H{"A quest answered?"}
    H -- no --> I["Clear both, roll new timers for both"]
    H -- yes --> J["The quest's scene or line plays"]
    B -- no --> K[Nothing]
    C -- no --> K
```

The social timer is rolled between the two timer settings when the actor enters high process, and
again when its `ADIA` event has an answer, with or without a quest. A check that finds no partner
does not roll it. So the actor checks again every frame until it finds one. The timer counts down
only while the actor is not in a scene.

The order is the order in which the actors entered the High level. When one leaves, the last actor of
the list takes its place. The distance is not compared.

A valid partner:

- is not the player, has no combat target, and is not disabled or deleted;
- is not in a conversation or a scene, has no request waiting, and is not sleeping;
- has a [countdown](../dialogue/mode.md) with the player at 0 or below;
- is within the social radius of the speaker (the interior setting indoors). Indoors the height
  difference must also be under 90 units.

Both actors must also be alive, not knocked down, and not unconscious. Both must run a package
with flag 0x02, be within 3000 units of the player, stand or sit (not part way into or out of a
seat), say no line, and not talk with the player. No pair is searched while an NPC's talk
package aims at the player.

No test of hostility between the two was found. Neither of them may be in a fight.

Each actor keeps a list of recent partners, and a partner on the list is skipped. A timer of 120 s
empties the whole list, then starts again. It goes down by the frame time once for each candidate
that the check tests, not once per frame. So the 120 s pass faster in a crowd. Example: with 4
candidates tested in each frame, the list is emptied after 30 s. An actor whose check stops keeps
its list.

The event carries the speaker's location, `R1` the speaker, and `R2` the partner.

### When no quest answers

The event goes into the story manager's queue, like every other event. The queue runs once per
frame, oldest event first, with a small time budget per frame, so the walk for one `ADIA` ends in
the same frame or a few frames later ([the order within one
frame](../ai/ai-process-levels.md#the-order-within-one-frame)). No timer runs on this path. When the
walk ends, the result goes back to both actors:

- No quest started: both actors leave the conversation at once, and their requests are cleared.
  The speaker rolls a new social timer.
- A quest started: both stay in the conversation, and both roll a new social timer.

The 20 s wait belongs only to `DialogueActivate` and the In Game Dialogue package, which send
their own `ADIA`.

When the answering quest's [scene](conversation-scenes.md) is about to begin, the
game checks both actors again by the partner rules above. A failed check stops the scene. A
partner that is in another dialogue makes the game try again after 1 s.

A conversation that no scene uses has no end of its own, and no walk starts. Both actors stay marked
as in a conversation and keep their packages, so the player sees nothing. Until the mark clears they
join no other random conversation. It clears when the actor leaves the High level, when a scene takes
or frees it, or when a conversation package ends.

## Walking together

The answering quest's scene takes the pair. The speaker walks because it sent the `ADIA` event
itself. In a scene that starts in another way the second actor walks
([who walks](conversation-scenes.md#who-walks)). Both get an In Game Dialogue package. The target
place is the partner, with the partner's radius plus 384 units. The scene's trigger distance is
`iAISocialDistanceToTriggerEvent`, raised to `iAIMaxSocialDistance` (500 units) when the speaker
sees the partner or both sit or sleep, plus 20 when their heights differ by more than 20 units.

- The scene pauses until the pair [has met](conversation-scenes.md#the-check-before-the-start). The
  partner gets a wait package, so it stays where it is.
- The speaker stops within 170 units of the partner, or the package's own radius when it has
  one. A height difference of more than 20 units adds 20 units to the radius.
- Once they have met, both turn to face each other, the partner gets the wait package again, and the
  scene resumes. A speaker at the High level can still walk its last steps then.
- A scene line starts at once, and the speaker turns while it talks
  ([facing the listener](scenes.md#facing-the-listener)).
- A speaker that enters combat on the way gives up the walk.
- The walk sets no speed at the High level. The speaker keeps the speed of its last package, so it
  mostly walks. The walk has no time limit: the
  speaker paths again when its goal is more than 100 units from the partner. A speaker that cannot
  move has no fallback, and no other conversation scene starts while it waits.

### The partner's wait package

The wait package is a copy of the default object Wait-For-Dialogue Package, which is
`zzzDEFAULTzzzWaitForDialogue` (`0x01CC5A`) in `Skyrim.esm`. It has two steps: a wait with
timeout 0 and "stop" on, then a travel to its own place within 1000 units. The copy is marked
"Must Complete" and is released when the dialogue ends.

- A wait with timeout 0 never ends by itself, so the partner waits with no time limit. A wait
  with no timeout given lasts 10 s.
- The partner stands still. The package sets no idle and no facing; the facing comes from the
  turn when the speaker arrives. A seated partner does not turn.
- The partner gets the package only when its AI runs every frame: when `DialogueActivate` fires
  its `ADIA`, and when the speaker arrives within 170 units.
- When the speaker's conversation ends, `DialogueActivate` succeeds and the partner picks a new
  package. Only a package with the release mark is replaced.

## The `DialogueActivate` procedure

The package's topic parameter is not used. Only the target and the place are.

```mermaid
stateDiagram-v2
    [*] --> Standing: seated or asleep, stand up first
    Standing --> Target
    [*] --> Target
    Target --> Failed: no target after one new look
    Target --> Failed: target dead
    Target --> GreetPlayer: target is the player
    GreetPlayer --> Done: walk up, face, open the conversation
    Target --> Waiting: target is an NPC, fire ADIA once
    Waiting --> Failed: no quest answered in 20 s
    Waiting --> Approach: a quest answered
    Approach --> Talking: within 170 units, both face
    Talking --> Finished: the conversation ends
    Finished --> Done: at the target place and target not the player, fire ADIA again
    Done --> [*]
    Failed --> [*]
```

While it waits for an answer, the target gets the short wait package, when the target is in
high or middle-high process.

### The player as target

1. The speaker walks until it is inside the package's place. When that place is not valid, it uses
   128 units around the player. It makes a new path when its goal is more than 100 units off.
2. The procedure can have a second place. When it has one, the player must be inside it too.
3. Both turn to each other if they stand.
4. The step of a [force greet](../ai/force-greet-procedure.md) runs. From then on the speaker does
   not walk again.

| The player | What happens |
| --- | --- |
| Walks away before the greet step | The speaker keeps following, with no time limit |
| Walks away during the greet step | The conversation still opens: there is no distance test |
| Is in a conversation, on a flying mount, at a crafting bench, or feeding | The speaker waits |
| Is in combat or in another menu | Nothing changes: there is no test |

The procedure succeeds when it asks for the conversation to open, also when the opening is then
refused. It fails only when the target is dead, or is still missing after one new look.

## Hellos in passing (`AHEL`)

`AHEL` comes from head tracking, not from the conversation check. It fires when an actor that is
not the player and not in a scene, and that walks along a path, picks a new head-tracking
target. The target must be another NPC, not the player and not in a scene, and the actor's
package must have flag 0x02. The event carries the location, `R1` the
actor, and `R2` the target. It does not use the greeting distance or timers of hellos to the
player.

The head-tracking target is chosen by the rules on the
[head tracking](../animation/head-tracking.md#the-default-target) page.

`AHEL` fires only when the new target differs from the old one, so an NPC greets another NPC in
passing only while the player is not a valid target.

## What a save keeps

For each high-process actor, the save keeps the idle chatter timer, the time of the last
conversation step, the recent-partner timer, the social timer, the waiting request, the
conversation countdown, the 5 s greeting timer, the partner, and whether it is in a conversation
([actor process data](../formats/ess-actor-process.md#high-block)). The recent-partner list and the
2.5 s greeting wait are not saved ([what a load does](speech-timers.md#what-a-load-does)). Each body
keeps its 20 s timer.
