---
type: Game Behaviour
title: Combat search
description: How a combat group searches for a target it lost - when the search starts and ends, the search points and their lifetimes, the searched area, what each member does, and the walk through a door.
tags: [engine, combat, combat-ai, npc, detection]
---

# Combat search

A combat group that has lost all its targets searches for them. `GetCombatState` returns 2 during
the search. A search counts as combat, so a drawn weapon stays drawn during all of it.

## Start and end

A search starts when all of these hold:

- the group has an active member and a target;
- every target is [lost](../ai/detection.md#keeping-a-combat-target);
- at least one member is engaged: it has one of the targets as its current target;
- fewer members flee than are active.

The player is not an active member, so a group with only the player never searches.

The test runs at every group update. A fight that starts on a detection value that
[does not count](../ai/detection.md#keeping-a-combat-target) has a lost target at once, so it
searches within a few frames: after the first combat update of the actor, which picks its target.

It ends when a target is no longer lost, when the target list is empty, or when at least as many
members flee as are active. At the end the area, the points, and the doors are cleared, and each
member sends a combat state event. Then the fight goes on, or combat ends.

## Search points

A search point is a place worth a look.

| Source | Place | Lifetime |
| --- | --- | --- |
| A hit less than 10 s old, at the start of the search | The attacker's place | 50 s |
| With no such hit: a last known position less than 30 s old | That position | 40 s, or 15 s when the target was never seen |
| A detection event less than 5 s old, at the start of the search | The event's place | 40 s |
| A hit by a listed target, during the search | The attacker's place | 50 s |
| A detection event during the search, more than 1 s after the last one and more than 64 units away from it | The event's place | 40 s |
| A [witness](detection-dialogue.md#detectfrienddie) to a killing or an attack | The killer's or attacker's exact place | 40 s |

- Two points within 128 units are the same point, with height counted for a quarter. The one with
  more time left stays.
- No limit on the number of points was found.
- A point is done when a member checks it or when its lifetime ends. One check clears every point
  within 256 units.

## The area

The area is set at the start and again every 5 s. Its centre is the average of the points, weighted
by the time each has left, and the old centre counts too. Its radius is the distance to the farthest
point plus 256 units. It stays between 1,280 and 2,048 units outdoors, and between 768 and 1,280
indoors.

The group shares one map of what it has seen, with a sight range of 1,536 units. When 99% is seen,
the map starts again.

## What each member does

A member waits 1 s and then repeats these steps. The first one that works wins:

1. Go to the most urgent point with at least 30 s left.
2. Go to an unseen part of the area, more than 384 units from another member's goal. One member
   plans at a time.
3. Go to a point with less than 30 s left.
4. Wander to a place more than 512 units away.
5. Go to the centre, when it is more than 128 units away.
6. Stand for 0.25 s.

After a step it may look at a load door in the area ([below](#the-walk-through-a-door)). Otherwise
it stands for 2.5 s when its goal was urgent, else for 1 s. Every 0.25 s it looks for a more urgent
point. A point is checked from up to 512 units away when the navmesh line to it is clear. The first
test of that comes after 2 s, and then one comes each second.

| Goal | Speed |
| --- | --- |
| A point with more than 45 s left | Run |
| Another point, or a door | Jog, level 1.66 |
| A part of the area, or the centre | Fast walk, level 1.33 |
| Wander | Fast walk, level 1.33: about 176 units a second for a human of the default type |

The search starts no look-around animation. The combat idles refuse the search state, and the idles
that look around, check the weapon, or stretch ask for an actor that is not in combat. So the player
sees the normal standing pose, the turning, and the spoken search lines: AlertIdle and LostIdle, 10
to 25 s apart ([detection dialogue](detection-dialogue.md)).

## The walk through a door

Each door is tried once, and the group stops after 3 failures. The searcher only looks as if it went
through:

1. It goes to the door's arrival point at a jog, about 271 units a second for a human.
2. It turns to face the door, within 5 degrees.
3. Its body fades out over 0.5 s.
4. 3 s after the fade began, it is turned by 180 degrees and fades in over 0.5 s, at the same place.

The door does not open, and no door animation or door sound is started. The NPC does not enter the
other cell. A race that cannot open doors never does this. Below the High process level there is no
walk or fade to see: the door is only marked as searched, and the door search then reaches 4,096
units instead of 384.

## After combat

When combat ends, the NPC sheathes at its next AI update, with no wait, and goes back to its
package. The time until the last target is
[dropped](detection-dialogue.md#when-a-group-drops-a-target) is the only delay. The weapon stays out
in these cases:

- the NPC is a teammate within 2,000 units of the player, and the player's weapon is drawn
  ([drawn weapon](../ai/follower-commands.md#drawn-weapon));
- the package has the Weapon Drawn flag;
- the NPC is seated, because the sheathing rule needs a standing actor.
