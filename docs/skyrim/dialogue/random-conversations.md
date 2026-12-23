---
type: Game Behaviour
title: Random conversations and NPC social events
description: How NPCs decide to talk to each other, greet each other, watch a fight, and find bodies, which sends the ADIA, AHEL, and DEAD story events, and how the pair walks together.
tags: [engine, ai, dialogue, story-manager]
---

# Random conversations and NPC social events

NPCs in the game talk to each other, say hello in passing, watch a fight, and react to a dead
body. Talking, hellos, and bodies each send a [story-manager](../quests/story-manager.md) event,
and vanilla quests start from them: `ADIA` (actor dialogue), `AHEL` (actor hello), and `DEAD`
(dead body). The quest then plays the conversation as a [scene](scenes.md) or a line.
The game itself says nothing between two NPCs: with no quest to answer `ADIA`, no line plays.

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
| 20 s | How long a checked body waits before another actor reacts to it |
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

A conversation that no scene uses ends in the update in which its walk would start. No timer runs
for this.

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
- The speaker walks. It runs only when the actor always runs. The walk has no time limit: the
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

## Watching a fight

Watching a fight is a reaction to detection. An actor starts to watch when it detects a fighter
and:

- the fighter is not the player, is alive, is in combat, and is not fighting the watcher;
- the watcher is not in combat, has no combat target, is not fleeing, and is not already
  watching;
- the watcher stands, sits, or sleeps, and runs a package with flag 0x04.

The watcher gets a [spectator override package](#override-packages) when it has one, otherwise a
Spectator package, unless it already runs a Guard-type package.

A watcher in a scene gets the Spectator package too, and the scene is told. The scene's "observing
combat" flags decide whether it pauses or ends ([scenes](scenes.md#actor-behaviour-flags)). The
player sees the actor leave its part, stand up, and look at the fight. Afterwards a normal scene
goes on, but a conversation scene that was paused does not. When the watcher gets its own spectator
override package, the scene is not told.

A watcher is not free for a random conversation, because its new package has no flag 0x02.

The Spectator package and the package of a body finder are built by the game. They are not forms in
the data.

### What a watcher does

The Spectator package has one step and never walks toward the fight. When it starts, the
watcher stands up from furniture if needed and ends any dialogue it is in.

The watcher keeps a list of threats: each attacker and its target. An entry is refreshed every
2 s while the watcher detects the attacker, and an entry not refreshed for
`fAISpectatorRememberThreatTimer` seconds (5 s in `Skyrim.esm`) is dropped.

The fight area is a box around every known attacker and target position. Each position is
widened by a threat distance: 512 units for melee and explosions, 256 for ranged attacks and
mines. The fight radius is the distance from the box's centre to the farthest participant, plus
that participant's threat distance.

```mermaid
flowchart TD
    A[Each AI update] --> B{"Threat list empty,<br/>or 2000 units or more<br/>from the fight centre?"}
    B -- yes --> C[Watching ends]
    B -- no --> D[Head-track the first threat's attacker]
    D --> E{"Comment timer at 0<br/>and not talking?"}
    E -- yes --> F["Roll the comment chance;<br/>on success say ObserveCombat,<br/>timer to 20 s"]
    E -- no --> G
    F --> G{"1.5 s since the last step<br/>and not moving?"}
    G -- yes --> H{"Inside the fight radius?"}
    H -- yes --> I["Sheathe the weapon, back off to<br/>the radius plus 128 units,<br/>end facing the centre"]
    H -- no --> J[Stay where it is]
```

The comment chance is `fAISocialchanceForConversation`, 10 percent in `Skyrim.esm`, indoors too.
The comment timer starts at 0, so the first comment can come as soon as watching starts. It
counts down only on updates that have a valid attacker. Watchers near the player update every
frame, so once the timer is over, a comment comes within a few frames.

### When watching ends

The watcher ends its dialogue, drops the Spectator package, and picks a new package in the normal
way: from its scene, then an alias, then its own list. There is no wait before it can watch again.
At the next detection of a fighter that passes the conditions, it watches again at once.

### Override packages

An actor base can name two lists of packages: one for watching a fight, and one for finding a body.
The first package in the list whose conditions pass is used. When none passes, the actor gets the
game's own package.

An override package can point at two references that the game fills in once, at the start. The
target has kind 5 and the location has kind 10, "reference of the interrupt". Index 0 is the
fighter, and index 1 is the body.

The override becomes the actor's normal current package:

- **Without "Must Complete"**, the next package evaluation replaces it, because the normal pick does
  not contain it. That comes after 15 s at the latest, at a new game hour, or when something asks
  for it.
- **With "Must Complete"**, it stays until its steps are done. The evaluation after that replaces
  it.

The [threat list and the 2000 units](#what-a-watcher-does) belong to the Spectator package, so they
do not stop an override. An override for a body does not start the body's 20 s timer, so other
actors can react to the same body.

In vanilla only `dunFellglow_LvlVampirePrisoner` and `dunFellglow_LvlVampirePrisoner02` have a
spectator override. It is `dunFellglow_PrisonersIgnoreCombat`, without "Must Complete". No actor
has an override for a body.

## Finding a body (`DEAD`)

Finding a body is also a reaction to detection. It needs:

- a dead body within 400 units that no actor has reacted to in the last 20 s;
- a finder whose package has flag 0x08;
- a finder that has not reacted to this body before;
- a finder that was in no fight group at the moment of the death. An actor that was in one never
  reacts to that body.

Then:

1. `DEAD` fires with `R1` the finder, `R2` the body, and the finder's location.
2. The finder ends any dialogue it is in.
3. The finder gets its dead-body [override package](#override-packages) when it has one, otherwise a
   ReactToDead package aimed at the body, with "Must Complete" on and its place near the body
   within 100 units.
4. The body's timer starts at 20 s, so no other actor reacts to it until the timer ends. An override
   package does not start it.

ReactToDead has three steps:

1. The finder walks to within 100 units of the body.
2. Within 400 units of the body, the finder says a `NoticeCorpse` line once, and waits while it
   speaks. The body's killer says nothing. Farther than 400 units, the finder skips the line. The
   step ends at once while the player waits or sleeps.
3. The finder stops any idle with the `ActionIdleStop` action, the package ends, and the finder
   picks a new package.

The finder does not stay at the body: there is no stay timer and no idle there.

### A body that cannot be reached

A loaded finder never gives up by itself. At each AI update, when it stands outside the 100 units
and has no path, it asks for a new one:

- With no path at all it stands where it is, and asks again.
- With a path that covers only a part of the way, it walks to the nearest point it can reach, stands
  there, and asks again.

There is no time limit, no limit on tries, and no jump to the body. The finder says no line, because
the line comes after the walk. Its package ends only when:

- it comes within 100 units, and then the package goes on as usual;
- the body is deleted;
- combat, a dialogue, an alarm, or another event removes the packages that the game made;
- the finder dies or unloads.

A normal package pick does not replace it. The body's 20 s timer runs on, so another actor may react
to the same body. Below the High level, the walk follows the rules of [that
level](../ai/ai-process-levels.md).

## What a save keeps

For each high-process actor, the save keeps the idle chatter timer, the time of the last
conversation step, the recent-partner timer, the social timer, the waiting request, the greeting
timers, the partner, and whether it is in a conversation
([actor process data](../formats/ess-actor-process.md#high-block)). The recent-partner list itself
is not saved. Each body keeps its 20 s timer.
