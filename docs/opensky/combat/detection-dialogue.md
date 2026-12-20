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

OpenSky has no combat groups. It treats the actors that fight one target as one group, and
derives the group's record from them a few times a second:

| Members | Record |
| --- | --- |
| None | Normal |
| At least one fights a target it detects | Combat |
| All search, and the record was Combat or Lost | Lost |
| All search, and the record was Normal or Alert | Alert |

A change of the record says the line from the diagram above, and a searching group says its
idle line on each search update. The waits are kept per group and per subtype, and a wait
starts only when a line was found. The idle wait comes from the two game settings.

`openskycli game state social` lists each group's record under `detection`.

- [WARNING] A fighter counts as within hearing range inside 4096 units of the player. The
  game's range was not found ([unverified values](../unverified-values.md)).
- DetectFriendDie: a few times a second OpenSky looks for actors that died since the last look
  and have a killer. Each living actor within 2048 units of the victim is a witness
  ([unverified values](../unverified-values.md)). A witness the rule above turns on the
  killer starts combat with it and says its line.
