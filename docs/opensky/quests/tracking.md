---
type: Subsystem
title: Quest tracking
description: How OpenSky keeps the misc switch and sends it to the journal movie.
tags: [engine, quests, journal, markers]
---

# Quest tracking

The game's tracking rules are on [the Skyrim page](../../skyrim/quests/tracking.md).

## The misc switch

A save without a value for the misc switch loads it as on.

The engine sends the switch to the movie as the fourth value of `onQuestsDataComplete`, the
"misc active" argument, so the row shows it.
