---
type: Subsystem
title: Papyrus event registrations
description: How OpenSky checks line of sight, tracked stats, and sleep for registered scripts.
tags: [engine, papyrus, events]
---

# Papyrus event registrations

The game's rules are on [the Skyrim page](../../skyrim/scripting/papyrus-registrations.md).

Some events reach a script only after it asks for them. The registration belongs to the
script instance that called the native: a quest, an alias, a reference script, or an active
magic effect. Other scripts on the same form do not hear the event. Registrations of a
script that no longer runs are dropped. The natives exist on `Form`, `Alias`, and
`ActiveMagicEffect`, like the update timers ([timers](papyrus-timers.md)).

## Line of sight

`RegisterForLOS(akViewer, akTarget)` asks for `OnGainLOS(akViewer, akTarget)` and
`OnLostLOS(akViewer, akTarget)` each time the viewer starts or stops seeing the target.
`RegisterForSingleLOSGain` and `RegisterForSingleLOSLost` ask for one event, and then the
registration ends. `UnregisterForLOS` ends it early.

The script coordinator checks every registered pair once a frame:

- The player as viewer sees a target when the target is inside the camera's field of view
  and a trace from the camera to the target meets no static collision. The field of view
  comes from the projection matrix.

- A pair the check cannot answer keeps its last state and sends nothing.

Where the wiki is silent, OpenSky chooses:

- A full registration reports the state it starts in: the first check sends `OnGainLOS` or
  `OnLostLOS`.
- A single registration whose state already holds fires on the first check.

- OpenSky does not save registrations.

## Tracked stats

`RegisterForTrackedStatsEvent()` asks for `OnTrackedStatsEvent(asStat, aiStatValue)` each
time a misc stat changes, with the stat's name and its new value. The stats are the misc
stats the journal shows; `Game.IncrementStat`, quests, crime, crafting, and other systems
raise them. The coordinator reads the world-state journal once a frame, so every change since
the last frame is reported, in name order. A loaded game is not reported as changes.
Registrations are not saved.

## Sleep

`RegisterForSleep()` asks for `OnSleepStart(afSleepStartTime, afDesiredSleepEndTime)` when the
player sleeps in a bed, and `OnSleepStop(abInterrupted)` when the player wakes (Creation Kit
wiki "OnSleepStart - Form", <https://ck.uesp.net/wiki/OnSleepStart_-_Form>). The times are in
game days passed. Waiting sends neither event. Registrations are not saved.
