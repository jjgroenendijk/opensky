---
type: Subsystem
title: Head tracking
description: How OpenSky picks what an actor looks at, and how the behaviour graph and the body turn to it.
tags: [engine, animation, actor, dialogue, scenes, app-ui]
---

# Head tracking

The game's rules are on two Skyrim pages: [head
tracking](../../skyrim/animation/head-tracking.md) and [turning the
body](../../skyrim/animation/body-turn.md).

## The look target

`HeadTrackingCoordinator` runs once per world update, after the packages and the scenes. For each
loaded actor it does this:

1. It fills the slots that follow from the state of the world, such as the combat target.
2. It takes the target of the highest filled slot, else the default target. For a script target it
   also runs the timer that looks away for a moment.
3. It finds the eyes of the target, and gives that point to the behaviour graph.

Scenes, talk, and packages fill their own slots through the ports of the session. `HeadLookSlots`
holds the slots of one actor as pure state, so a test needs no world. The social pass picks the
default target ([random conversations](../dialogue/random-conversations.md)). It reads the detection
records that the perception pass keeps for each pair of actors.

An actor with no target that walks looks at a point on its path. That point is raised to the height
of its eyes.

## The head

OpenSky writes two graph variables: `bHeadTracking` and `TargetLocation`. The node
`BSLookAtModifier` of the graph then turns the bones, with the limits, speeds, and gains of the
behaviour file. So the turn blends in and out as the graph says, and each creature turns its own
bones. The graph answers with `LookAtOutOfRange` when the target is out of reach.

The clip events `HeadTrackingOff` and `HeadTrackingOn` hold the head ahead during an attack.

The section `[HeadTracking]` of the INI files is read when the game data loads. The settings for
glances come from the game settings. They are 0 in the vanilla game, so a vanilla actor never
glances. When a mod sets them, OpenSky moves the look point around the eye. Each actor starts its
cycle at a point taken from its form ID, so a crowd does not glance together.

A speaking actor's [lip track](lip.md) adds a small pitch, yaw, and roll after the graph. It turns
`NPC Neck [Neck]` and `NPC Head [Head]` with every bone under them. A skeleton without these bones
is left as it is. The eyes move as face morphs, not as bones ([face
morphs](../actors/face-morphs.md)).

## The body

When the graph reports a target out of reach, the body may turn. `BodyTurnFacts` holds what the
world says about that body: seated, on a path, in a fight, or held by its package. The rule that
reads it is pure. The turn itself goes through the NPC's mover, so it plays the turn clips.

`Actor.SetLookAt` with pathing turns the body whatever the head can reach. The actor's package waits
while this look holds the body.
