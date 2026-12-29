---
type: Subsystem
title: Detection schedule
description: The limits OpenSky puts on the perception pass.
tags: [engine, ai, perception, detection]
---

# Detection schedule

The game's schedule is on [the Skyrim page](../../skyrim/ai/detection-schedule.md). The
[detection](detection.md) page gives the formula for one observer and one target.

## When a pair is due

After a check, the pair is due again by [the game's
intervals](../../skyrim/ai/detection-schedule.md#how-often-a-pair-is-checked). The observer itself
always asks, so a pair waits at most 1 second. An observer that fights also asks as a member of its
group. A pass has no random interval here, because it only lists the actors.

## Limits and repeatability

Every observer against every target, with a ray per pair, grows fast with the world. Three
limits keep it bounded, and each reports what it cut:

- At most 128 pairs. The nearest pairs win, and a counter shows how many were dropped. A silent cut
  would read as "nothing else was near".
- At most 8 pairs checked per step, the longest due first. The value of a check does not depend on
  the time since the last one.
- An observer whose stored reactions were cleared goes first: the next step checks all its pairs,
  before its usual 8 and on top of them. The session's facts about it are read again too, even when
  its [update band](../core/update-bands.md) would wait.
- An observer in combat checks a target that is neither the player nor its combat target at
  0.75 times the range. OpenSky divides the distance by 0.75, which gives the same result.

- At most 8 steps per frame, like combat and actor values.

The list of actors is refreshed once per frame and sorted by `ReferenceKey`. Every change is a
pure function of the elapsed time. So two runs with the same inputs give the same values.
