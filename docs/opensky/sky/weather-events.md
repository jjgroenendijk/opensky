---
type: Subsystem
title: Weather events
description: How OpenSky ends a weather's visual effect.
tags: [engine, weather, sound, thunder, sky]
---

# Weather events

The game's rules are on [the Skyrim page](../../skyrim/sky/weather-events.md).

With no transition the old art stops and the new art starts in the same frame, because `p` is
already 1. When a new transition starts while an older old effect still runs, that one is
removed at once.
