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

A tick takes at most twice as many steps as
the scene has phases, plus four, and repeats a scene at most once, so it cannot loop forever.

## Looping lines

OpenSky says the line again after a pause drawn
from the action's `DMIN` to `DMAX` range, until the action's end phase ends. A looping line does not
hold its phase: the phase ends when its other actions or its completion conditions say so, and the
loop stops with it.

## Package actions

A procedure that OpenSky cannot run yet counts as done at
once. This is OpenSky's choice, so that a scene with such a package does not wait forever.

[WARNING] A done package action keeps its actor until its end phase ends, or until the scene
ends. The Creation Kit does not say this; it is OpenSky's reading. Without it, an actor who sits
down in an early phase stands up and walks back to its schedule before the scene moves on. In
`MQ101Scene4`, the first prisoner kneels at the block in one phase, and the action holds them
for two more.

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

A save stores the playing scenes in the `SCNS` chunk, and the pause time of each paused scene
in the `SCNP` chunk ([world chunks](../formats/save-world-chunks.md)). After a load, a
scene goes on from the same phase with the same running actions, still paused if it was.
The gap after a conversation scene is not saved: after a load, the next conversation scene may
begin at once.

So OpenSky starts and plays such scenes too. Their lines are silent, because the speaker has
no loaded body to speak from.

OpenSky gives such a line no length, so it ends on the next tick.

`Skyrim.esm` has 1,706 scenes the catalog can name. Of the scenes whose actors are all
forced-reference aliases and whose actions are dialogue or timers, 26 were played with no
loaded cell. `DialogueWinterholdInnInitialScene` plays four phases, one line each, between
its two speakers and ends.
