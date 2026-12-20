---
type: Subsystem
title: Dialogue menu
description: How OpenSky targets a speaker, drives dialoguemenu.swf, owns the selection, and routes input for a conversation.
tags: [engine, ui, dialogue, menu, interaction, swf]
---

# Dialogue menu

The game's menu contract is on [the Skyrim page](../../skyrim/ui/dialogue-menu.md).

This page covers how the player talks to an NPC in OpenSky: the use key on an actor, and the
input and pause rules around the menu.

## Talk targeting

An actor under the crosshair becomes a normal crosshair target with the action "Talk". So the HUD
prompt and the compass marker reach it with no extra work. Pressing the use
key sends a talk event with the speaker's session-stable `ReferenceKey`. Dialogue selection,
"said" state, and saves all name a speaker that way.

### Why actors are not in the collision trees

The [interaction](../world/interaction.md) ray tests the fixed collision of each cell. Actors are
not in it, and should not be. An actor has no placed collision, and it moves every frame. The
collision trees are built once per cell, so putting actors in them would mean a rebuild each time
someone took a step.

Instead, talk targeting reuses the exact test [melee combat](../combat/melee.md) uses: the
closest distance between two segments. A view ray is a segment and an actor is a capsule, so one
call gives the answer. [Detection](../ai/detection.md) line of sight was not used. It answers
"can this observer see that actor", about one pair. Targeting has to rank every loaded actor
against one ray.

### Walls and filters

Talk targeting tests no walls itself. The actor hit counts only when it is nearer than the
nearest solid hit on the same ray, whether that solid thing can be used or not. So a shopkeeper
behind a closed door is hidden by a door that opens, and does not talk.

An actor is a candidate when two things hold:

| Rule | Why |
| --- | --- |
| Alive | The same death state combat reads, so the two cannot disagree |
| Not hostile | A fighting actor speaks from the combat category, and selection offers only category 0 |

Having something to say is not a rule. A speaker whose topics all fail their conditions still
opens a menu with an empty list. The condition trace can explain "this actor had nothing to say".
A prompt that silently never appears cannot be explained.

The talk distance is the interaction reach. The install gives no separate number. A different
number would make an actor the crosshair shows as a target that the use key then refuses.

## A menu that leaves the world running

So each menu declares a world rule when it opens:

- pauses the world: the default for every other menu;
- leaves the world running: only the dialogue menu.

The world is paused while any open menu pauses it. So the system menu opened over a
conversation still stops the world, and closing it gives the running world back
([menu mode](menu-mode.md)).

This means the input route and the pause are separate. Held world keys are released when input
moves to the menu, not when the world pauses. Otherwise a key held into a menu that does not pause
would keep moving a camera no one steers.

## The measured movie contract

Measured with `openskycli menu dialogue` and `openskycli swf action-run --movie
dialoguemenu.swf`.

The movie's own entry points do not set `eMenuState`, so OpenSky writes it, reading the value from
the class constant.

OpenSky does not call `SetSelectedTopic`. It writes `iSelectedIndex` and then calls `UpdateList`,
which moves the entry clips.

## Who owns the selection

The engine's menu model has rows, a cursor, and three states: greeting, topic list, response.
The movie's fourth state, `TRANSITIONING`, is left to the movie, because it only animates between
the others. A fourth engine state that copied an animation frame would be a second clock to keep
in step.

The engine owns the selection here, unlike the [journal](journal.md), where the movie
owns it. This follows from `SetSelectedTopic` above: the movie has no cursor to trust. The movie
still gets every key, so its focus art and sounds still run.

A row with no text falls back to the topic's editor ID, then its FormID, because a row with no label
cannot be chosen on purpose.

## Subtitles

With no line, the HUD subtitle holder is hidden, not only emptied, because an empty field in a
visible holder is an empty box on screen. OpenSky writes both the drawn text and the bound variable.
The holder stays hidden until a line is set.

The HUD stays under the dialogue menu in `DialogueMode`, which hides the HUD's subtitle. While a
conversation is open, the menu's own `SubtitleText` shows the line. A line is cleared when the
player moves on and when the conversation ends.

## Input

| Event | Effect |
| --- | --- |
| Up, Down | Moves the selection. Stops at the ends, does not wrap |
| Accept | Chooses the selected topic, or moves past the current line |
| Cancel | Leaves the conversation |
| Left, Right | Nothing. It is one vertical list |
| Pointer | Not routed |

The pointer event carries a movement, but a movie hit test needs a stage position. So the
dialogue menu ignores it, like the [inventory](inventory-menu.md) and
[system](system-menu.md) menus.

## A conversation

A greeting is chosen when the conversation opens, so a say-once greeting is spent and its result
script runs. Its `TCLT` links are dropped, not used as the topic list. A greeting is said over
the offered topics, and taking its links would replace the list the player is about to read.

Choosing a topic records "said" state, runs the response's result script fragments, and returns
the linked topics. The links are kept until the line ends, not asked for again, because asking
again would run the result scripts again. A response with no links goes back to a new general
list, because a say-once line may have just changed it. A goodbye response closes the
conversation.

OpenSky ends a conversation on the next world step after the player is moved, or the speaker
dies or leaves the loaded actors. A disabled actor leaves them too. A speaker that was never a
loaded actor, such as a talking activator, keeps its menu. A dead actor cannot talk, which is the
same rule talk targeting uses to leave dead actors out. An actor that force-greets the player
during another conversation closes it and opens its own.

## Movie entry points not used

The [AS2 scope decision](../decisions/swf-as2-scope.md) requires every host function OpenSky does
not implement to be a counted no-op, listed here:

| Entry point | Why |
| --- | --- |
| `OnVoiceReady`, `SkipText` | The engine side moves on when a voice file ends, so the movie needs no voice timing |
| `SetAllowProgress`, `StartProgressTimer` | The same gate from the movie's side, with its 750 ms `ALLOW_PROGRESS_DELAY` |
| `AdjustForPALSD` | Standard-definition TV layout. No use on macOS |

Each response run is said in the speaker's voice, with lip movement, through the dialogue
speech channel ([audio decoding](../audio/audio-decoding.md)). When a run's voice file plays to
its end, the menu moves on as Accept does. A run with no voice file waits for Accept. Accept
during a run cuts its voice off and starts the next one.

## Commands

- `menu dialogue --text` reads each text field from the three string tables. `menu dialogue --down
  2` moves the selection two rows.
