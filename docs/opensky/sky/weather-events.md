---
type: Subsystem
title: Weather events
description: How OpenSky fades sky statics and ends a weather's visual effect.
tags: [engine, weather, sound, thunder, sky]
---

# Weather events

The game's rules are on [the Skyrim page](../../skyrim/sky/weather-events.md).

## Sky statics

A cell build marks each reference whose base a weather's `TNAM` lists, with the reference's own
FormID on the draw. The weather step gives each marked reference an alpha every frame, and the
draw reads it by that FormID, so no cell is rebuilt.

Such a shape always sits in the alpha-test list, also when it is opaque. A whole one draws there.
One that fades draws in the blended pass, with the fade in its alpha. A hidden one draws nowhere
and casts no shadow.

## Visual effect

To stop the art, OpenSky raises `StopEffect` on the art's graph. The graph counts as handling it
when it declares the event. The art then stays the full 3 s. Without a graph, or while the graph
still loads, the art goes at once.

With no transition the old art stops and the new art starts in the same frame, because `p` is
already 1. When a new transition starts while an older old effect still runs, that one is
stopped at once.
