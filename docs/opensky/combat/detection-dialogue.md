---
type: Subsystem
title: Combat detection dialogue
description: How OpenSky builds combat groups, their record of a target, and the detection lines.
tags: [engine, dialogue, combat, detection, ai]
---

# Combat detection dialogue

The game's rules are on [the Skyrim page](../../skyrim/combat/detection-dialogue.md).
OpenSky builds the lines of a record change and the two idle lines.

## In OpenSky

A few times a second OpenSky reads the record that each [combat group](groups.md) has of its
members' targets:

| The group's knowledge of the target | Record |
| --- | --- |
| No member has it as its target | Normal |
| Noticed, and detected now | Combat |
| Lost | Lost |
| Anything else | Alert |

A change of the record says the line from the diagram above, and a searching group says its
idle line on each search update. The waits are kept per group, target, and subtype, and a wait
starts only when a line was found. The idle wait comes from the two game settings.

`openskycli game state social` lists each group's record under `detection`.

- [WARNING] A fighter counts as within hearing range inside 4096 units of the player. The
  game's range was not found ([unverified values](../unverified-values.md)).
- DetectFriendDie is said by a [witness](groups.md#witnesses) that turns on the killer.
