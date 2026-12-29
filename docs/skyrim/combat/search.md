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
by the time each has left. The old centre counts as one more point with 20 s left. Only points in the
same cell or worldspace as the point with the most time left count, and the old centre can be that
point. Its radius is the distance to the farthest of these points, height included, plus 256 units.
It stays between 1,280 and 2,048 units outdoors, and between 768 and 1,280 indoors. When the centre
is then farther from the strongest point than the radius, it is pulled back to exactly the radius
from that point.

- The first area has no old centre. The end of a search clears it.
- When no point is left at a renewal, the area stays as it is.
- When there is no point at the first setting, the places of the members are used. The weight of a
  member is 1 − (distance to its target)² / 4,096², and at least 0.01. When no member can be used,
  there is no area.

## The shared map

The group shares one map of what it has seen. One part of the map is one navmesh triangle. The map
holds the triangles whose centre lies inside the area, with the height difference counted three
times. A triangle with the "Overlapping" flag is left out.

At most once a second, every member that is in the same cell or worldspace as the area and stands on
the navmesh marks triangles, the player too. A triangle is seen when all of these hold for one
member:

- its centre is within 1,536 units;
- its centre is at most 90 degrees to either side of the way the member faces. This is a half
  circle, not the view cone;
- a straight walk over the navmesh from the centre to the member is possible. A border of the
  navmesh, a closed edge, and a navmesh with no part in the map stop it.

The walk must end in exactly the triangle of the member. A triangle within 40 units in height is taken
as the member's own at once, else the one with the smallest height difference.

Every triangle on that walk is seen too. No ray is tested against walls, and light, sneaking, and
eyes play no part.

When more than 99% of the triangles are seen, all marks go away and the area is made again at once.
Size does not count. The map follows a new area only when the centre moved more than 64 units or
the radius changed by more than 128. Triangles that stay in the map keep their marks.

## What each member does

A member waits 1 s and then repeats these steps. The first one that works wins:

1. Go to the most urgent point, when it has at least 30 s left.
2. Go to an [unseen part](#the-choice-of-an-unseen-part) of the area.
3. Go to the most urgent point with any time left.
4. [Wander](#the-wander).
5. Go to the centre, when it is more than 128 units away.
6. Stand for 0.25 s.

The most urgent point is the one with the most time left. Its distance plays no part. It must lie
inside the member's own [combat area](combat-area.md). Two members may go to the same point. When
step 1 finds no path, step 3 can try the same point again.

After each step that worked, the member looks at a load door when one fits ([the walk through a
door](#the-walk-through-a-door)). Otherwise it stands. It stands for 2.5 s when the last point it
set out for had more than 30 s left at that moment, else for 1 s. The other steps do not reset this.
Nothing turns it while it stands, so it looks along its last walk.

Every 0.25 s the member tests the points that were made since the last test. When a new one has at
least as much time left as the last point it set out for had then, the member stops its step and
starts again from step 1. Before its first point, any new point is enough.

### Checking a point

A point is checked from up to 512 units away, when the straight walk over the navmesh between the
point and the member is free. The member does not need to see or face it.

The 512 units are measured from the real point, with height. The walk starts at the point. A point off
the navmesh is moved to the nearest triangle, just inside its edge. The walk succeeds when it reaches
the horizontal place of the member. Height is not compared, so a member on the floor above can pass,
and the member need not stand on the navmesh.

- When this holds already at the start, the member does not walk. It turns to the point, to within
  5 degrees, and the point is done.
- Otherwise it walks. The first test comes after 2 s, and then one comes each second. The point is
  done when a test passes or when the walk ends.
- When no path is found, the step fails and the point stays.

The place of an archer on a wall is first moved straight down to the navmesh, or to the nearest
triangle when none lies below. The member walks there, and the end of the walk clears the point.

### The choice of an unseen part

The goal is the unseen triangle with the smallest sum of the length of the path to it and its
straight distance to the most urgent point. The point must be in the same cell or worldspace. With
no such point, the shortest path decides. Nothing is random. The goal must also pass these tests:

- it is more than 384 units from the goal of every member's present path;
- a full path to it exists;
- the member is at most 8,192 units from the centre of the area.

One member plans at a time. While its path is searched, step 2 fails at once for the others, and
they go on with step 3.

Once a second the walk ends early when some member has seen the goal by now and the walker is near
enough:

An open edge leads on to another triangle, also one in a neighbouring navmesh.

| Open edges of the goal triangle | Near enough |
| --- | --- |
| 1 | 256 |
| 2 | 384 |
| 3 or none | 512 |

### The wander

The game picks a random point up to 512 units to each side of the member on both horizontal axes.
The goal is a triangle of the area that is more than 512 units from the member, with the smallest
sum of path length and distance to the random point. So the place lies just past 512 units, roughly
in a random direction. When no triangle fits, a partial path is taken. Whether the triangle was seen
does not matter.

### The speeds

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

There is no chance: when a door fits, the member looks at it. The door is the nearest load door in
straight distance that passes all of these:

- it lies in the area;
- it is within 384 units, or 4,096 below the High process level;
- no other member is at it now;
- the group has not looked at it yet;
- the search for a path to it has not failed four times. The failures are counted for each door. The
  path search reaches 512 units.

A race that cannot open doors never does this. The searcher only looks as if it went through:

1. It goes to the door's arrival point at a jog, about 271 units a second for a human.
2. It turns to face the door, within 5 degrees.
3. Its body fades out over 0.5 s.
4. 3 s after the fade began, it is turned by 180 degrees and fades in over 0.5 s, at the same place.

A [new point](#what-each-member-does) with enough time left stops this step too, and so does the
end of the search. When the fade has begun, the member is then turned by 180 degrees at once and
fades in from its present transparency. When it has not reached the door yet, nothing is turned or
faded. In both cases nobody looks at that door again in this search. An attack has no rule of its
own here, but the hit makes a new point.

The door does not open, and no door animation or door sound is started. The NPC does not enter the
other cell. Below the High process level there is no walk or fade to see. The goal of the move is
then the arrival place in the other cell, and the door is marked as done at its end.

## After combat

When combat ends, the NPC sheathes at its next AI update, with no wait, and goes back to its
package. The time until the last target is
[dropped](detection-dialogue.md#when-a-group-drops-a-target) is the only delay. The weapon stays out
in these cases:

- the NPC is a teammate within 2,000 units of the player, and the player's weapon is drawn
  ([drawn weapon](../ai/follower-commands.md#drawn-weapon));
- the package has the Weapon Drawn flag;
- the NPC is seated, because the sheathing rule needs a standing actor.
