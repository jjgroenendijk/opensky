---
type: Subsystem
title: Animation events
description: "How OpenSky raises animation events: the five sources and the coordinator, matching names, the action position, animation objects, and the events it handles."
tags: [engine, animation, audio, camera, behavior-graph]
---

# Animation events

The game's rules are on [the Skyrim page](../../skyrim/animation/animation-events.md).

## Sources

Five runtimes raise annotations, and all five send them to `AnimationEventCoordinator`:

- the player's third-person graph, through its event queue. The first-person graph runs the same
  clips, so it is not read, or every sound would play twice;
- the NPC idles. A player idle runs on the player's graph, so the idle runtime's copy of its
  events is not sent;
- the object graphs, such as the sawmill and traps;
- each NPC's and creature's own graph ([actor graphs](actor-graphs.md)). Its idle events
  are not sent again by the idle runtime;
- the graphs of the effects on an actor ([effect graphs](effect-graphs.md)). Their
  events count as the actor's.

The coordinator first passes every event on to the graphs of the effects on its source, so a
hand effect hears its caster's release event.
OpenSky matches against the clip's own graph only, with the same two tries. A text matched by its
part before the dot raises that event with the payload, and its whole text also reaches the
listeners. It writes no warning for a dropped name.

The action happens at the source's feet: the player's capsule, an NPC's moved or placed position,
or an object's placed position. A source that is not loaded does nothing.

## Animation objects

OpenSky loads the model of an animation object at the draw, so `AnimObjLoad` does nothing.

The idle runtime runs these, because it holds the clip and the actor's skeleton. When an idle plan
loads, it reads the annotations of its clips and resolves each named `ANIO` to a model and a bone,
the same way as the prop the graph names ([idle runtime](idle-runtime.md#prop)).

An actor shows one prop, so a drawn object replaces the graph's prop. The player has no playback
of its own, so a player idle shows no object.

## Events the graph handles

`make rank-gaps` counts such an event as done when a graph of the clip's own folder waits for it
([gap report](../tools/gaps.md)). A graph of another folder does not count. A door graph waits for
`Open`, and so does the Helgen tower wall, which hears it from the dragon on it
([furniture graphs](../../skyrim/world/furniture.md#the-furniture-graph)).

## Function events

`make rank-gaps` also counts an event as done when a script registers for it, because the
script VM delivers it ([gap report](../tools/gaps.md)).

## Footsteps no record answers

OpenSky does not correct the misspelled footstep names, because no source says the game does.

## Events the game ignores

OpenSky takes no action on these events either, and `make rank-gaps` counts them as done.

## Camera shake

`CameraShake` lasts `CameraShake.defaultDuration`. The payload gives only the strength, and no
setting gives the length ([kill cam](../camera/kill-cam.md#camera-shake)).
