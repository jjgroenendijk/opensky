---
type: Game Behaviour
title: Scenes
description: How scenes start, move through phases, run actions, speak lines, end, and what the game does with scenes far from the player.
tags: [engine, dialogue, quests, papyrus, runtime-state]
---

# Scenes

A scene is a short script a quest owns: phases run in order, and each phase starts actions
such as a line of dialogue or a wait. The record layout is on the
[scene records](../formats/scenes.md) page. Lines are chosen by the
[dialogue runtime](runtime.md), so a scene line follows the same selection rules as
a line in the dialogue menu.

Source for the rules: the Creation Kit wiki, <https://ck.uesp.net/wiki/Category:Scenes>, "Scene",
"Phases", and "Actions".

## Starting

A scene starts only while its quest runs. A scene that already plays is left as it is.

Starting runs the begin fragment, then enters phase 1 ([frame by frame](#one-phase-frame-by-frame)).
A forced start skips the wait for a busy actor.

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

`ForceStart()` on a scene that already plays ends it and does not start it again. Its actors are
still in it, so the stop hits the scene itself: its end fragment runs, then its begin fragment, and
the scene ends once a fragment has returned. No phase runs in between. To play the scene again, a
script waits until `IsPlaying()` is false and starts it then. A playing scene that has no actor is
the exception: nothing stops it, and it goes back to its first phase. `ForceStart()` needs a running
quest, like `Start()`.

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
| Death | The actor is killed, or a scene starts with an actor that is dead or reanimated | Never by itself |
| Combat | The actor enters combat | An actor leaves combat |
| Dialogue | A conversation between the player and the actor begins | The conversation ends, or a scene update finds no such conversation |
| Watching a fight | The actor gets the game's watch-a-fight package | That package ends |

When an actor joins a scene, the game tests only one of its states. It takes the first that
holds: in combat, in a conversation with the player, watching a fight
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

The scene keeps one mark for each of three pause reasons: combat, dialogue, and watching a fight.
There is one mark per reason, not one per actor. So the first actor that leaves combat lifts the
combat reason for all. A pause by death has no reason of its own. Any later resume, of any actor,
lifts it when no other reason is left. A pause by death at the start of a scene has no effect,
because the start itself lifts the pause.

## Pause and resume

A paused scene does no phase work: no phase starts or ends and no action is updated. So a timer
does not count, a looping line does not count down, and a package action is not checked. A line
that is being said goes on, and the scene sees that it ended after the resume.

A resume starts again every action that ran and is not done, except dialogue actions:

- a timer action keeps the time it already counted;
- a package action starts at the top of its package list and takes the first package that can
  run.

A [conversation scene](conversation-scenes.md) is not resumed this way. Only its own walk test
lifts its pause.

An actor that dies during a scene ends its actions at the next scene update, not at the moment of
death. A running package action, and a dialogue action whose line has started, are then done, and
the phase can end one frame later. A dialogue action whose line has not started has no such test.

## Phases

A phase starts when its start conditions pass. Otherwise it is skipped. Starting a phase runs its
begin fragment, then starts each action whose range covers the phase. An action with no end phase
ends in its start phase.

### One phase, frame by frame

The game updates scenes once per frame, while no menu pauses it. For each running quest it goes
over all its scenes twice. The first pass starts waiting scenes, lifts the start pause, and does
the final stop. The second pass does the phase work.

A step with a script fragment holds the scene until the script returns. A step without one is
answered at once. The table is for a scene without fragments.

| Frame | What happens |
| --- | --- |
| 0 | The scene is marked as playing |
| 1 | The actors are tested and held. The begin fragment of the scene is sent. Phase 1 is chosen. The scene is paused |
| 2 | The pause is lifted. The start conditions of the phase are tested. When they pass, the phase's begin fragment is sent |
| 3 | The fragment has returned. The phase counts as entered, and its start conditions no longer matter |
| 4 | Every action whose range covers the phase starts and gets its first update. Then the completion is tested |

The end of a phase takes more frames:

1. An action that ends in frame k is first seen as done in frame k + 1. That frame sends the
   phase's end fragment.
2. In frame k + 2 the phase number goes up. Nothing else happens.
3. In the next frame the start conditions of the next phase are tested.

So a phase with no actions, or with actions that all end at their start, takes 4 frames. A phase
with one line of no length takes about 6. A timer action counts the frame time already in the
frame it starts. When its time is up it sends an event, is done in the next frame, and is seen as
done in the frame after that.

A skipped phase costs exactly one frame. No fragment is sent and no action starts. Several phases
never pass in one frame.

### When a phase is complete

- A phase with completion conditions ends when they pass, whatever its actions do. They are
  tested in every frame from the action step on. For example, phase 2 of `MQ101`'s first scene
  waits for stage 12.
- A phase with none ends when all actions whose last phase is this one are done. A looping line,
  and an action that goes on past this phase, do not hold it.
- Once the end fragment is sent the phase ends, even when the conditions turn false again.
- An action that still runs past its last phase is stopped in the action step of the next phase,
  not at the end of its own phase.

The Creation Kit's [Scenes Tab](https://ck.uesp.net/wiki/Scenes_Tab) page gives the phase end as
a choice: "End when all actions are complete" (the default) or "End on conditions". The
[Category:Scenes](https://ck.uesp.net/wiki/Category:Scenes) page says either one ends the phase.
In `Skyrim.esm`, 738 phases add `IsSceneActionComplete` to their conditions, which would do
nothing if actions alone could end them.

Conditions are checked with the player as subject, no target, and the scene's quest as the
alias quest.

### After the last phase

```mermaid
flowchart TD
    L[Last phase ended] --> R{"Flag 0x08, and the scene's<br/>conditions pass?"}
    R -- yes --> P["Reset all actions, choose phase 1.<br/>Its begin step runs in the next frame"]
    R -- no --> E[Send the scene's end fragment]
    E --> S[Next frame: release the actors]
    S --> Q{Flag 0x02?}
    Q -- yes --> T[Stop the quest]
    Q -- no --> D[Done]
```

## Actions

| Type | What the game does |
| --- | --- |
| 0, dialogue | The action's alias names the speaker. The topic's responses are selected for that speaker, the winner is marked said, and its result script runs. The action lasts as long as the line. |
| 1, package | The actor in the action's alias runs the action's packages ahead of its own schedule. The action is done when the package ends ([package actions](#package-actions)). |
| 2, timer | Lasts the `SNAM` duration in seconds. |

An action whose alias is empty is done at once. The Creation Kit says a scene goes on when an
actor is dead or disabled, and an empty alias is the same case. A dialogue action
whose topic has no passing response for the speaker is also done at once.

The game ends an action at its start in these cases:

| Action | Done at its start when |
| --- | --- |
| Dialogue | The alias is empty, or the speaker is dead, reanimated, disabled, or deleted |
| Dialogue | The topic is missing, or no response passes for the speaker |
| Package | The alias is empty or not an actor, or the actor is dead, reanimated, disabled, or deleted |
| Package | None of the action's packages can run for the actor |
| Any | Another scene holds the actor |

Whether the actor is loaded is not part of these tests.

An action whose actor the player talks to in the dialogue menu is skipped for that frame and does
not hold its phase. An action skipped at the phase start starts in the first later frame of the
phase in which the actor is free. When nothing else holds the phase, the phase ends first and the
action is lost, unless it also covers the next phase. The clock of a running action stands still
while it is skipped. The sound of a line goes on, and its end is seen at the next update.

A dialogue action has three flags of its own:

| Flag | Name | What it does |
| --- | --- | --- |
| `0x8000` | Face target | The speaker's body may turn to its listener ([facing the listener](#facing-the-listener)) |
| `0x10000` | Looping | The line is said again after a pause, as described below |
| `0x20000` | Head-track player | The speaker looks at the player and talks to the player |

Without `0x20000`, the speaker looks at the reference of the action's `HTID` alias, and an
empty `HTID` clears its head tracking.

### Facing the listener

Between NPCs a line starts at once, whatever way the speaker faces. The head looks at the listener
from the start of the line. Without `0x8000` only the head turns. With it the body turns too, once
the listener is [out of the head's reach](../animation/head-tracking.md#the-reach-of-the-head).
Example: a listener 90 degrees to the side moves only the head. One 120 degrees to the side turns
the body as well. A speaker that sits, walks, or runs some packages [does not turn its
body](../animation/body-turn.md#when-the-body-does-not-turn).

A line can wait only while its speaker still holds the player as its dialogue target, for example
from a greeting that has not ended. The test then uses the player, not the listener:

```mermaid
flowchart TD
    A{"0x8000 set, the speaker holds the player<br/>as dialogue target, and can track the player?"} -- no --> S[Line starts]
    A -- yes --> B{"Player within 20 degrees of the head's front,<br/>or 80 when the speaker moves at 5 units a second?"}
    B -- yes --> S
    B -- no --> C{"The body may turn, and the graph<br/>says the player is out of reach?"}
    C -- yes --> W[Line waits]
    C -- no --> S
```

The angle of this test is flat, and the wait has no time limit. The two limits are
`fAIMinAngleRangeToStartSceneDialogue` and `fAIMaxAngleRangeMovingToStartSceneDialogue`.

A speaker that still says another line is cut off. The voice stops at once, and the new line
starts on a later update. This happens when the old line comes from another source: a hello,
idle chatter, a script's `Say`, or another scene. Two lines of one scene never cut each other,
because an action ends only when its line and the padding after it have ended. A line that was
not started when its phase ends is lost.

The line also waits while the speaker's body loads.

A dialogue action with flag 0x10000 loops. The Creation Kit says "the actor will loop the dialogue
in this action (within a random time between the specified Min and Max seconds)" ([Scenes
Tab](https://ck.uesp.net/wiki/Scenes_Tab)).

### Package actions

The Creation Kit says a scene's package overrides every other package of the actor. When the action
starts, the game takes the first package of its list that can run: the package's conditions, its
template's conditions, and its schedule must pass. The package takes its place at once, at every
[process level](../ai/ai-process-levels.md), also for an unloaded actor.

- The other packages of the list do not run after it.
- The game chooses again only after a pause, or when something replaced the package. Conditions that
  turn false later do not take the package away and do not complete the action.
- While the actor holds a scene package it makes no picks of its own.
- A complete action keeps its package on the actor until the action's last phase has passed. Then
  the actor picks from its own packages again.

The Creation Kit says: "Package actions are completed when the package reaches the Done
state. Actions with packages that have no Done state can never be completed." The Done state means
that a step with `FNAM` succeeded ([when a package
ends](../ai/package-schedules.md#when-a-package-ends)). A running action is complete then, or when
its actor dies or is disabled. These do not complete it: the end or a repeat of the tree without
such a success, a failed step, and time. So a travel package is done when the actor arrives, and a
sleep package when the actor is in the bed. Sandbox, Eat, Follow, GuardPost, and HoldPosition have
no `FNAM` step.

A phase without completion conditions waits for such an action with no time limit, until something
stops the scene. Until then the scene sends no end fragment. In the vanilla plugins 148 of 3,496
package actions have no `FNAM` step, and 19 of these end in a phase without conditions. Example: in
`MQ201ElenwenOfficeScene` the scene rests in its last phase while Gissur has his sandbox package.

When something replaces the package while the actor stays in the scene, the next update of the scene
starts the action again from the top of its list. A complete action is then no longer complete. A
package that lies on top for a short time, such as a talk, only makes the action wait.

In a fight with no combat flag on the actor, the scene goes on, and the package stays but does not
run. The action waits until the fight is over. This is inferred from parts that were read.

### Line length

A voiced line lasts as long as its voice file plus `fGameplayVoiceFilePadding`. The game
default is 0.25 seconds, and `Skyrim.esm` sets 0.5. The file is
`sound\voice\<plugin>\<voice type>\<name>.fuz` ([voice files](../formats/fuz.md)). Its length
is the playing time in the xWMA packet table. The voice type is the speaker's `VTCK`.

A response with no voice file lasts the time of its text: the number of characters times
`fAIDefaultSpeechMult`, plus the same padding. The game default is 0.05 seconds per
character, and `Skyrim.esm` sets 0.15. There is no lower and no upper limit. A line with no
response text counts as 20 characters.

Example, with the `Skyrim.esm` values: 30 characters last 30 x 0.15 + 0.5 = 5 seconds, and a
line with no text lasts 20 x 0.15 + 0.5 = 3.5 seconds.

`fDialogSpeechDelaySeconds` is not used by the game. `fSubtitleSpeechDelay` is the length of a
line that a reference other than an actor says without a voice file
([lip sync](../animation/lip-sync.md#how-long-a-line-lasts)).

A line is not started for a speaker that is farther from the camera than the voice output model
allows on any one axis: the `INFO`'s own model, else the 3D dialogue default, whose maximum is 3000
([lip sync](../animation/lip-sync.md#what-stops-a-line)). A scene without flag 0x10 (interruptible)
skips this distance test, so its lines are tried at any distance. A line that never starts leaves
the speaker silent, and its action ends on a following update.

A save loaded while a line waits for its voice file ends that line at once.

### Emotion

A dialogue action has an emotion type (`DEMO`, 0 to 7) and value (`DEVA`, 0 to 100). The
types are those of a response: 0 neutral, 1 anger, 2 disgust, 3 fear, 4 sad, 5 happy,
6 surprise, 7 puzzled. The strength is the value divided by 100.

In each frame the game takes the face of an actor from the first of these that applies:

1. The dead or sleeping face, then fear at full strength while it flees, then the combat face.
2. The emotion of the actor's last response (`TRDT`), when it is not neutral.
3. The scene emotion: that of the **last action in the scene's list that belongs to this
   actor**, whether it runs or not. A package or timer action counts as neutral with strength 0.
4. While the actor is silent, the normal face from its `Mood`, at 0.5. While it speaks, no shape.

Emotions 2 and 3 use the `Dialogue*` shapes while the actor speaks, else the `Mood*` shapes
([mood and combat](../actors/face-morphs.md#mood-and-combat)). The response emotion is set when a
line starts. It stays after the line until the actor's next line starts or
its conversation ends. So the scene emotion shows only before the first line and after a neutral
line. The rule is the same inside and outside a scene.

When the actor leaves the scene, its scene emotion becomes neutral with value 0, and the face
follows the mood again. No older emotion is remembered.

Example: an actor's first action is a happy line with a neutral response, and its last action in
the list has anger 50. The actor looks angry at 0.5 during the happy line.

## Time

The game counts scene time in frame time: real seconds times the global time multiplier, at
most 1/6 second per frame. Phases, timers, and the pauses of a looping line all use it. The
game's time scale has no part in it. Scenes do not update while a menu pauses the game.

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

While the quest runs, every way of ending takes the same two steps as
[after the last phase](#after-the-last-phase): the end fragment is sent, and in the next frame the
actors are released. The stop quest flag (0x02) is tested last. When the quest no longer runs,
the scene ends at once.

## Idles

A scene record has no idle fields. Idles come from three places:

- a package action's package plays its own idle list ([package
  idles](../animation/idle-runtime.md#package-idles));
- a line plays its response's speaker idle (`SNAM`) on the speaker and its listener idle
  (`LNAM`) on the actor it looks at, when the line starts;
- a fragment calls `PlayIdle`.

A line also turns the speaker's head toward its `HTID` alias ([head
tracking](../animation/head-tracking.md)). These idles play without their own conditions, because
the author picked them.

When the game starts the speaker and listener idles in a line is not known.

## Fragments

Scene fragments are in the `VMAD` tail of the `SCEN` ([VMAD](../formats/vmad.md)). Slot 0x01 is
the begin fragment and 0x02 the end fragment. A phase fragment has flag 0x01 for phase begin
and 0x02 for phase end.

## Scenes far from the player

The game starts a scene whose actors are not loaded, and plays it. A scene that waits on a
completion condition waits the same way while its actors are unloaded.

A line whose speaker has no loaded body ends at once.

A far-away [conversation scene](conversation-scenes.md) has its own rules for
[a partner in an unloaded cell](conversation-scenes.md#a-partner-in-an-unloaded-cell).
