---
type: Subsystem
title: Scene runtime
description: How scenes start, move through phases, run actions, speak lines, end, and save.
tags: [engine, dialogue, quests, papyrus, runtime-state]
---

# Scene runtime

A scene is a short script a quest owns: phases run in order, and each phase starts actions
such as a line of dialogue or a wait. The record layout is on the
[scene records](../formats/scenes.md) page. Lines are chosen by the
[dialogue runtime](dialogue.md), so a scene line follows the same selection rules as
a line in the dialogue menu.

Source for the rules: the Creation Kit wiki, <https://ck.uesp.net/wiki/Category:Scenes>,
"Scene", "Phases", and "Actions". Where the wiki is silent, OpenSky's choice is marked below.

## Starting

A scene starts only while its quest runs. A scene that already plays is left as it is.

Starting runs the begin fragment, then enters phase 1.

## Actors in two scenes

An actor plays in one scene at a time. A scene holds its actors from the moment it enters a
phase until it ends. A second scene that needs a held actor waits before its first phase:

- If the scene that holds the actor has flag 0x10 (interruptible), it is stopped, and the new
  scene takes the actor. A [conversation scene](conversation-scenes.md) always counts as
  interruptible.
- Otherwise the new scene waits. It tries again on every tick.
- An optional actor (actor `LNAM` flag 0x02) never makes a scene wait. Its actions are done at
  once while another scene holds it, like an empty alias.

`ForceStart()` stops every playing scene that shares an actor with the new scene, then starts
it. Source: the Creation Kit pages "ForceStart - Scene" and "Scene".

`ObjectReference.GetCurrentScene()` returns the playing scene that holds the reference. A
scene that still waits for the actor does not count, so the read agrees with the one-scene
rule above.

## Actor behaviour flags

Each scene actor has a behaviour `DNAM`. The bits come in four pairs, one pair per kind of
event. In each pair the low bit pauses the scene and the high bit ends it. The names are from
xEdit's `wbDefinitionsTES5.pas`.

| Event | Pause bit | End bit |
| --- | --- | --- |
| The actor dies | 0x01 | 0x02 |
| The actor fights | 0x04 | 0x08 |
| The player talks to the actor | 0x10 | 0x20 |
| The actor watches a fight | 0x40 | 0x80 |

- An actor with no `DNAM` has 0x1A: death ends, combat ends, dialogue pauses. This is also the
  most common value in `Skyrim.esm`.
- When both bits of a pair are set, the pause bit wins.
- No actor in `Skyrim.esm` sets 0x01, but the game handles it like the other pause bits.
- The scene's `VNAM` holds only the editor's "set all" choice. The game does not read it.

The game tests the flags when something happens to the actor, not on every update:

| Event | Tested when | Pause lifted when |
| --- | --- | --- |
| Death | An actor of a scene is killed | Never by itself |
| Combat | The actor enters combat, or joins a scene while it fights | The actor leaves combat |
| Dialogue | A conversation between the player and the actor begins | The conversation ends, or a scene update finds no player conversation |
| Watching a fight | The actor gets the engine's watch-a-fight package, or joins a scene while it runs one | That package ends |

An actor watches a fight when it runs the package the engine builds for a spectator
([watching a fight](random-conversations.md#watching-a-fight)).

```mermaid
stateDiagram-v2
    [*] --> Playing
    Playing --> Paused: a pause bit matches
    Paused --> Playing: no pause reason is left
    Playing --> Ended: an end bit matches
    Paused --> Ended: an end bit matches
    Ended --> [*]
```

An end bit that matches while the quest runs queues the end of the scene, so the scene stops
a moment later. With the quest stopped, the scene stops at once.

A paused scene does nothing: no phase starts or ends and no action is updated. So a timer does
not count, a looping line does not count down, and a package action is not checked. A line
that is being said is not cut.

The scene remembers three pause reasons: combat, dialogue, and watching a fight. A death pause
has no reason of its own, so any later resume also lifts it. The scene goes on when no reason
is left. Then each running action that is not a dialogue action starts again: a timer keeps
the time it had left, and a package action gives its package to the actor again.

A dead actor's dialogue or package action is done at once. The game also lets a scene go on
past a dead actor.

OpenSky checks each actor of a playing scene on every tick instead. The result is the same,
except that a death pause stays for as long as the actor is dead. It moves each running
action's start time forward by the length of the pause, so a timer or a line keeps the time it
had left.

## Phases

The runtime keeps the current phase, whether it was entered, the running actions, and the
completed actions:

1. A phase is entered when its start conditions pass. Otherwise it is skipped and the next one
   is tried.
2. Entering runs the phase's begin fragments, then starts each action whose start phase is
   this phase.
3. A phase with completion conditions is done when they pass, and only then. A phase with
   none is done when every action whose end phase is this phase has finished. An action with
   no end phase ends in its start phase. For example, phase 2 of `MQ101`'s first scene waits
   for stage 12.
4. Finishing completes the actions that should end by now, runs the phase's end fragments, and
   moves to the next phase.
5. After the last phase, a scene with flag 0x08 (repeat while true) starts again from phase 1
   when its scene conditions pass, with no wait. Otherwise it ends.

The Creation Kit's [Scenes Tab](https://ck.uesp.net/wiki/Scenes_Tab) page gives the phase end as
a choice: "End when all actions are complete" (the default) or "End on conditions". The
[Category:Scenes](https://ck.uesp.net/wiki/Category:Scenes) page says either one ends the phase.
OpenSky follows the choice, for two reasons:

- The data: in `Skyrim.esm`, 1,133 phases have completion conditions and an action that ends
  in them. 738 of those add `IsSceneActionComplete` to the conditions, which would do nothing if
  a finished action already ended the phase.
- The reference game: scenes such as `IvarsteadSSScene` and `MorthalInitialScene` stay in their
  first phase while its condition (`GetVMQuestVariable ::pGo_var`, `GetDistance`) is false,
  although that phase's actions are done at once.

Conditions are checked with the player as subject, no target, and the scene's quest as the
alias quest. Several phases can pass in one tick. A tick takes at most twice as many steps as
the scene has phases, plus four, and repeats a scene at most once, so it cannot loop forever.

The game itself takes several frames for one phase, because each step waits for the one
before it. A fragment adds the time the script needs to return.

```mermaid
sequenceDiagram
    participant S as Scene
    participant P as Script
    S->>P: phase begins
    P-->>S: fragment returned
    Note over S: next frame: actions start
    Note over S: a later frame: all actions done
    S->>P: phase ends
    P-->>S: fragment returned
    Note over S: next frame: next phase
```

One phase with one line of no length takes about 5 to 7 frames this way. A phase whose start
conditions fail is skipped, one phase per frame. OpenSky runs these steps in one tick.

## Actions

| Type | What OpenSky does |
| --- | --- |
| 0, dialogue | The action's alias names the speaker. The topic's responses are selected for that speaker, the winner is marked said, and its result script runs. The action lasts as long as the line. |
| 1, package | The actor in the action's alias runs the action's packages ahead of its own schedule. The action is done when the package reaches its Done state. |
| 2, timer | Lasts the `SNAM` duration in seconds. |

An action whose alias is empty is done at once. The Creation Kit says a scene goes on when an
actor is dead or disabled, and an empty alias is the same case for OpenSky. A dialogue action
whose topic has no passing response for the speaker is also done at once.

The game ends an action at its start in these cases:

| Action | Done at its start when |
| --- | --- |
| Dialogue | The alias is empty, or the speaker is dead, disabled, or deleted |
| Dialogue | The topic is missing, or no response passes for the speaker |
| Package | The alias is empty or not an actor, or the actor is dead, disabled, or deleted |
| Package | None of the action's packages can run for the actor |
| Any | Another scene holds the actor |

Whether the actor is loaded is not part of these tests. An action whose actor the player talks
to in the dialogue menu is skipped for that frame and does not hold its phase.

A dialogue action has three flags of its own:

| Flag | Name | What it does |
| --- | --- | --- |
| `0x8000` | Face target | The line waits until the speaker faces its listener: within `fAIMinAngleRangeToStartSceneDialogue` (20 degrees), or within `fAIMaxAngleRangeMovingToStartSceneDialogue` (80 degrees) while the speaker moves at 5 units a second or faster |
| `0x10000` | Looping | The line is said again after a pause, as described below |
| `0x20000` | Head-track player | The speaker looks at the player and talks to the player |

Without `0x20000`, the speaker looks at the reference of the action's `HTID` alias, and an
empty `HTID` clears its head tracking. Without `0x8000`, the line starts at once, whatever way
the speaker faces.

A speaker that still says another line is cut off. The voice stops at once, and the new line
starts on a later update. This happens when the old line comes from another source: a hello,
idle chatter, a script's `Say`, or another scene. Two lines of one scene never cut each other,
because an action ends only when its line and the padding after it have ended. A line that was
not started when its phase ends is lost.

The line also waits while the speaker's body loads.

A dialogue action with flag 0x10000 loops. The Creation Kit says "the actor will loop the dialogue in
this action (within a random time between the specified Min and Max seconds)"
([Scenes Tab](https://ck.uesp.net/wiki/Scenes_Tab)). OpenSky says the line again after a pause drawn
from the action's `DMIN` to `DMAX` range, until the action's end phase ends. A looping line does not
hold its phase: the phase ends when its other actions or its completion conditions say so, and the
loop stops with it.

### Package actions

The Creation Kit says a scene's package overrides every other package of the actor. While a
package action runs, the [package selector](package-schedules.md#scene-packages) picks
from the action's packages instead of the actor's own list. When the action ends, the actor
goes back to its own list. The runtime asks for the packages again on every tick, so a scene
that a save restored gives them back.

The Creation Kit says: "Package actions are completed when the package reaches the Done
state. Actions with packages that have no Done state can never be completed." So a travel
package is done when the actor arrives. Sandbox, wander, sleep, and eat never end; their
phase needs completion conditions. A procedure that OpenSky cannot run yet counts as done at
once. This is OpenSky's choice, so that a scene with such a package does not wait forever.

[WARNING] A done package action keeps its actor until its end phase ends, or until the scene
ends. The Creation Kit does not say this; it is OpenSky's reading. Without it, an actor who sits
down in an early phase stands up and walks back to its schedule before the scene moves on. In
`MQ101Scene4`, the first prisoner kneels at the block in one phase, and the action holds them
for two more.

### Line length

A voiced line lasts as long as its voice file plus `fGameplayVoiceFilePadding`. The engine
default is 0.25 seconds, and `Skyrim.esm` sets 0.5. The file is
`sound\voice\<plugin>\<voice type>\<name>.fuz` ([voice files](../formats/fuz.md)). Its length
is the playing time in the xWMA packet table. The voice type is the speaker's `VTCK`. The
file is read off the main actor, and the line's clock starts when the length is known. The
clock already runs while the audio waits out `fSpeechDelay` and the lip lead, so the action ends
about audio end + padding − start delay ([lip sync](lip-sync.md#how-long-a-line-lasts)). The audio
itself plays on to its end.

A response with no voice file lasts the time of its text: the number of characters times
`fAIDefaultSpeechMult`, plus the same padding. The engine default is 0.05 seconds per
character, and `Skyrim.esm` sets 0.15. There is no lower and no upper limit. A line with no
response text counts as 20 characters.

Example, with the `Skyrim.esm` values: 30 characters last 30 x 0.15 + 0.5 = 5 seconds, and a
line with no text lasts 20 x 0.15 + 0.5 = 3.5 seconds.

`fDialogSpeechDelaySeconds` is not used by the game. `fSubtitleSpeechDelay` is the length of a
line that a reference other than an actor says without a voice file
([lip sync](lip-sync.md#how-long-a-line-lasts)).

A line is not started for a speaker that is farther from the camera than the voice output model
allows on any one axis: the `INFO`'s own model, else the 3D dialogue default, whose maximum is 3000
([lip sync](lip-sync.md#what-stops-a-line)). A scene without flag 0x10 (interruptible) skips this
distance test, so its lines are tried at any distance. A line that never starts leaves the speaker
silent, and its action ends on a following update.

A save loaded while a line waits for its voice file ends that line at once.

### Emotion

A dialogue action has an emotion type (`DEMO`, 0 to 7) and value (`DEVA`, 0 to 100). The
types are those of a response: 0 neutral, 1 anger, 2 disgust, 3 fear, 4 sad, 5 happy,
6 surprise, 7 puzzled.

When a line starts, the emotion of its response (`TRDT`) goes on the speaker. On each update
the face uses that emotion when it is not neutral. When it is neutral, the face uses the
emotion of the speaker's running scene action; with several, the last one in the scene's list
wins. So the scene emotion shows only while the response has none, and between lines. It lasts
as long as the action runs. The strength is the value divided by 100.

OpenSky shows the scene emotion for the length of the line, not between lines.

## Time

The game counts scene time in frame time: real seconds times the global time multiplier, at
most 1/6 second per frame. Phases, timers, and the pauses of a looping line all use it. The
game's time scale has no part in it. Scenes do not update while a menu pauses the game.

OpenSky's scene time is game seconds divided by the time scale. It runs at the same speed
while the game clock runs, and it stops when the game clock stops, for example in a menu. It
differs when the game clock jumps: a wait, or a script that sets the hour, also moves scene
time.

## Scene flags

| Flag | Name | What the game does |
| --- | --- | --- |
| `0x01` | Begin on quest start | The scene starts when its quest starts |
| `0x02` | Stop quest on end | When the scene has ended, its quest stops |
| `0x04` | | Nothing reads it. The editor names it "show all text" |
| `0x08` | Repeat while true | After the last phase, the scene starts again from phase 1 at once while its conditions pass. When they fail, it ends |
| `0x10` | Interruptible | Another scene that needs one of its actors stops it |

When a quest stops, every one of its scenes stops, with or without `0x01`.

## Ending

Each way runs the end fragment. A scene with flag 0x02 (stop quest on end) stops its quest. The
game tests the flag when the scene has ended. OpenSky stops the quest only when the scene
finished on its own, so a scene that a script or its stopping quest ends does not stop the
quest a second time.

## Idles

A scene record has no idle fields. Idles come from three places:

- a package action's package plays its own idle list ([package idles](idle-runtime.md#package-idles));
- a line plays its response's speaker idle (`SNAM`) on the speaker and its listener idle
  (`LNAM`) on the actor it looks at, when the line starts;
- a fragment calls `PlayIdle`.

A line also turns the speaker's head toward its `HTID` alias ([head tracking](head-tracking.md)).
These idles play without their own conditions, because the author picked them.

[WARNING] When the game starts the speaker and listener idles in a line is not known. OpenSky
starts both with the line.

## Fragments

Scene fragments are in the `VMAD` tail of the `SCEN` ([VMAD](../formats/vmad.md)). Slot 0x01 is
the begin fragment and 0x02 the end fragment. A phase fragment has flag 0x01 for phase begin
and 0x02 for phase end. A fragment with no script runtime to run it is noted as not run in the
trace, not dropped.

## State and saving

A playing scene has a world-state component, `scene`, keyed by the `SCEN`. A scene that is not
playing has no component, so the baseline is "not playing" and costs nothing. Playback writes
the component only when the state changed, because any write to a base record rebuilds the
loaded cells.

A save stores the playing scenes in the `SCNS` chunk, and the pause time of each paused scene
in the `SCNP` chunk ([world chunks](../formats/opensky-save-world-chunks.md)). After a load, a
scene goes on from the same phase with the same running actions, still paused if it was.
The gap after a conversation scene is not saved: after a load, the next conversation scene may
begin at once.

## Scenes far from the player

The game starts a scene whose actors are not loaded, and plays it. This was observed in the
Windows reference game through the bridge plugin's scene readout
([reference game](../tools/reference-game.md)):

- During the opening cart ride, far-away scenes such as `IvarsteadSSScene`,
  `DialogueRiftenSS02Scene`, and `MorthalInitialScene` play while every actor is unloaded. Each
  waits in its first phase on a completion condition, as above.
- `WindhelmIntroScene`, started with `StartScene` from Riverwood, ran its 2.5 s timer and five
  lines with both speakers unloaded, then ended. It did the same after a save made during the
  scene was loaded.

So OpenSky starts and plays such scenes too. Their lines are silent, because the speaker has
no loaded body to speak from.

A line whose speaker has no loaded body ends at once. Read again on 2026-11-04 (1.7.104), with
the bridge's `processLevel` readout: from Riverwood, `WindhelmIntroScene` ran its 2.5 s timer,
then all five lines in about 0.5 s, twice. Both speakers were at process level 3, the lowest.
OpenSky gives such a line no length, so it ends on the next tick.

A far-away [conversation scene](conversation-scenes.md) does not play. It waits before its first
phase until both partners have a loaded body. `WindhelmOengulHermirScene3`,
`RiftenGrandPlazaScene30`, `RiftenBeggarSnilfScene`, and `CWDialogueSoldiers02Scene` stayed in
phase 0 for 45 s in the reference game, with enabled actors at process level 3 and no actor in
another scene. Each of their quests has the event `ADIA`. The quests of `WindhelmIntroScene`,
`IvarsteadSSScene`, and `MorthalInitialScene`, which did play, have no event.

## Observed on the install

In a new game in the Riften market at 06:00, after 4 hours of rest, the plaza scenes took
turns over 160 seconds: `RiftenGrandPlazaScene40` waited about 20 seconds for its pair and
played its lines, and `RiftenGrandPlazaScene05` and `03` ended while they waited. None waited
longer than a walk across the market.

`Skyrim.esm` has 1,706 scenes the catalog can name. Of the scenes whose actors are all
forced-reference aliases and whose actions are dialogue or timers, 26 were played with no
loaded cell. `DialogueWinterholdInnInitialScene` plays four phases, one line each, between
its two speakers and ends.

## Not done yet

- A conversation partner does not walk to the other partner before the scene begins. The game's
  walk is in [walking together](random-conversations.md#walking-together).
- The check on a waiting conversation pair follows the game's list. An actor with no running
  package is not held back by the package flag, and a sandbox that allows conversation counts
  as the flag. A partner with no loaded body makes the scene wait and starts no walk.
