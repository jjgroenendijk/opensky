---
type: Game Behaviour
title: Scripts of a response
description: When the begin and end scripts of a dialogue response run, how the menu waits for the end script, and what happens when a line is cut.
tags: [game, dialogue, papyrus, quests]
---

# Scripts of a response

A response can have a begin script and an end script ([result scripts](runtime.md#result-scripts)).
Many quests move on through the end script. Example: an NPC says a line, its end script calls
`SetStage`, and the next topics need that stage.

Statements marked "inferred" were not seen directly. Nothing on this page was tested in a running
game.

## In the dialogue menu

Each script runs once for a response, also when the response has several parts.

| Moment | What happens |
| --- | --- |
| The player chooses a topic | The begin script is sent in the same step. The voice is not loaded yet, and the line does not wait for the script |
| A middle part ends | The next part starts. No script runs |
| The last part ends: its voice and the normal padding | The end script is sent |
| A skip on a middle part | The next part starts. No script runs |
| A skip on the last part | The end script is sent at once. The voice goes on |

The greeting that opens the menu follows the same times. Its begin script runs when the menu opens.
When a conversation is resumed and the greeting is not said again, its begin script is most likely
sent again, and no end script.

### The next topics wait for the end script

The menu picks the next topics after the end script has finished. So a stage that the script sets
counts in the conditions of those topics.

```mermaid
flowchart LR
    choose[Topic chosen] --> begin[Begin script sent]
    begin --> parts[Parts are said]
    parts --> last[Last part ends or is skipped]
    last --> endScript[End script runs]
    endScript --> done[End script has finished]
    done --> list[Next topics are picked and shown]
```

- The menu waits for the whole script, and at least one frame. That a `Utility.Wait` in the script
  holds the menu too is inferred.
- A response without an end script goes on at once.
- During the wait the speaker is silent and no list is shown. A skip does nothing.
- No time limit was found. The [countdown](mode.md#the-countdown) does not close the menu during the
  wait.
- The back key closes the menu. During the first greeting it is only a skip, so there it does
  nothing.

A first list is already built while the greeting is said. It is built again after the greeting's end
script.

### Invisible Continue

The next response is picked after the end script has finished. The game builds the list and takes
the first topic that passes. The begin script of that response runs at that moment. A skip on the
last part cuts the voice, and then the end script runs.

### A close of the menu

- A goodbye heard to its end: the menu closes after the end script has finished.
- A goodbye skipped on its last part: the menu closes at once. The end script waits until the voice
  ends or is cut.
- The back key, or a close by the game: the close waits for no script. The end script waits for the
  voice that still plays ([when the menu closes](mode.md#when-the-menu-closes)).
- The speaker unloads or dies: the current part is cut. The end script runs only when at most one
  more part was left.

## The "said" mark

The game marks a response as said together with its begin script: at the choice in the menu, and at
the start of the line outside it. It sets the mark again together with the end script. The time for
the reset hours is stored both times, so the hours count from the end of the line. A response
without scripts gets the mark at the same moments. A [refusal](runtime.md#a-refusal) never gets it.

## Outside the menu

Hellos, idle talk, combat lines, scene lines, and `Say` on an actor near the player share these
rules:

- The begin script runs in the update in which the sound starts, after the voice file has loaded. In
  a response with several parts it runs at the start of each part.
- The end script runs once, when the last part ends.
- Nothing waits for these scripts, also no scene action.

| Case | Begin script | End script |
| --- | --- | --- |
| The line is cut while it plays | Has run | Runs at the cut |
| The line is cut with parts left | Has run | Most likely runs at the cut, and again at the end when the rest is still said |
| The line is dropped while its voice loads | Does not run | Does not run |
| The voice file is missing | Runs | Runs. The length of the line comes from its text |
| The speaker's body is not loaded | Runs | Runs at the next update. There is no sound |
| The speaker unloads or leaves the High level | Has run | Runs, because that cuts the voice |
| The speaker dies | Has run | Runs, because the death cuts the line. Waiting lines are dropped |

- A speaker that is not an actor runs the begin script at each part and the end script after the
  last.
- An NPC that calls out before it force-greets most likely sends the end script at the start of the
  line.
- `Say` on a dead actor or on one far away has [its own rules](../scripting/papyrus-world-reads.md).
