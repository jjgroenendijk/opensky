---
type: Subsystem
title: Scene runtime
description: How OpenSky runs scenes: its choices where the wiki is silent, scene time, ending, and the saved scene state.
tags: [engine, dialogue, quests, papyrus, runtime-state]
---

# Scene runtime

The game's scene rules are on [the Skyrim page](../../skyrim/dialogue/scenes.md).

Where the wiki is silent, OpenSky's choice is marked.

OpenSky follows the choice "End on conditions", for the two reasons on the Skyrim page.

A scene is always in one of eight stages, and `SceneStage` names them. Each tick makes two passes
over the playing scenes. The first pass takes the actors of a waiting scene, lifts the start pause,
and does the final stop. The second pass does one step of the phase:

```mermaid
stateDiagram-v2
    [*] --> waiting
    waiting --> held: the actors are free, begin fragment
    held --> conditions
    conditions --> conditions: a phase is skipped, or the scene repeats
    conditions --> entering: phase begin fragment
    entering --> entered
    entered --> running: the actions start
    running --> leaving: phase end fragment
    leaving --> conditions: next phase
    conditions --> ending: end fragment
    ending --> [*]: actors released, quest stopped
```

A stage that sent a fragment waits until the script returns: until the event left the queue and no
call of the script is suspended. A script that still loads counts as running.

A forced start of a scene that already plays leaves it as it is.

## Scene time

Scene time is the sum of the world's frame times. Each is at most 1/6 second, and Slow Time makes
it shorter. A pausing menu, a wait, and the game clock do not move it. Hellos, idle chatter, and the
social timers count in it too.

## Actor events

The runtime compares what each held actor does with the last frame, and tests the behaviour flags
only when something began or ended. After a load, the first frame only looks.

## Skipped and ended actions

The action step tries in each frame to start the actions of the phase that have not started. An
action whose actor talks to the player is passed over, so it starts when the talk is over. The start
time of a running timer moves on by each frame it is skipped, which holds its clock. A package, or a
line whose length is known, is done in the first action step that finds its actor dead. A package is
done too when its actor is disabled.

## Emotion

The scene gives each actor it holds one emotion, and `FaceMorphCoordinator` keeps it. The
emotion of an actor's last line stays after the line, on the mood shape. `clearEmotion` takes it
away when the scene lets go of the actor, or when the dialogue menu closes.

## Looping lines

OpenSky says the line again after a pause drawn
from the action's `DMIN` to `DMAX` range, until the action's end phase ends. A looping line does not
hold its phase: the phase ends when its other actions or its completion conditions say so, and the
loop stops in the action step of the next phase.

## Package actions

The runtime asks the package coordinator for each running action in every update. The coordinator picks
a package only at the first question of an action. When another action replaced the package,
`scenePackagesWereReplaced` says so, and a done action starts again. The note is not saved, so a done
action stays done after a load. When no package can run, the actor keeps its own package and the action
is done.

[WARNING] A done package action keeps its actor until the first action step after its end phase, or
until the scene ends. The Creation Kit does not say this; it is OpenSky's reading. Without it, an
actor who sits down in an early phase stands up and walks back to its schedule before the scene
moves on. In `MQ101Scene4`, the first prisoner kneels at the block in one phase, and the action
holds them for two more.

## Line length

The file is read off the main actor, and the line's clock starts when the length is known. The clock
already runs while the audio waits out `fSpeechDelay` and the lip lead, so the action ends about
audio end + padding − start delay ([lip
sync](../../skyrim/animation/lip-sync.md#how-long-a-line-lasts)). The audio itself plays on to its
end.

[WARNING] OpenSky
starts both with the line.

## Fragments

A fragment with no script runtime to run it is noted as not run in the trace, not dropped.

## State and saving

A playing scene has a world-state component, `scene`, keyed by the `SCEN`. A scene that is not
playing has no component, so the baseline is "not playing" and costs nothing. Playback writes
the component only when the state changed, because any write to a base record rebuilds the
loaded cells.

A save stores the playing scenes in the `SCNS` chunk, the pause time of each paused scene
in the `SCNP` chunk, and the stage, the pause reasons, and the scene clock in the `SCNG` chunk
([world chunks](../formats/save-world-chunks.md)). A load moves the start times to the clock of the
new session. After a load, a
scene goes on from the same phase with the same running actions, still paused if it was.
The gap after a conversation scene is not saved: after a load, the next conversation scene may
begin at once.

So OpenSky starts and plays such scenes too. Their lines are silent, because the speaker has
no loaded body to speak from.

OpenSky gives such a line no length, so it ends one frame after its start.

`Skyrim.esm` has 1,706 scenes the catalog can name. Of the scenes whose actors are all
forced-reference aliases and whose actions are dialogue or timers, 26 were played with no
loaded cell. `DialogueWinterholdInnInitialScene` plays four phases, one line each, between
its two speakers and ends.
