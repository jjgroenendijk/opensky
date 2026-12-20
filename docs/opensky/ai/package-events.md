---
type: Subsystem
title: Package events
description: When OpenSky runs the begin, end, and change events of a package.
tags: [engine, ai, packages, papyrus]
---

# Package events

The game's rules are on [the Skyrim page](../../skyrim/ai/package-events.md).

OpenSky runs the begin event when a package's tree starts and the end event when its machine
completes. A failed machine runs no end event. It runs the change event whenever the actor
leaves the package, whether it completed or not: another package replaced it, its scene or
alias let the actor go, or a fight, a conversation, or death paused its tree. An actor that
unloads leaves its package with no change event.
