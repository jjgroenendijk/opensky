---
type: Game Behaviour
title: Papyrus event registrations
description: When a line of sight registration sees its target, which tracked stats send an event, when the sleep events come, and what a save keeps.
tags: [engine, papyrus, events]
---

# Papyrus event registrations

## Line of sight

`RegisterForLOS(akViewer, akTarget)` sends `OnGainLOS` and `OnLostLOS` for one pair of viewer and
target. A line of sight check asks if something stands between the two.

### The player as viewer

1. The check starts at the camera, in first and in third person. It is never the head.
2. The ball around the target's model must touch the view volume of the camera. If it does not, the
   target counts as not seen, and no ray is cast. A target with no model can use a ball of radius 1.
3. Up to three rays go to the target's X and Y. Their height is the target's Z plus 0.75 of its
   height, then 0.5, then 0.25. The height is the top minus the bottom of its bounds.
4. The first ray that hits nothing, or hits the target itself, means "seen".
5. When all three fail and the target is an actor, it still counts as seen when the player's own
   detection of it says so.

The far limit of the camera is the only maximum distance.

| Target | What blocks a ray | What does not block |
| --- | --- | --- |
| An actor | Unidentified, static, animated static, clutter, projectile, biped, trees, props, terrain, ground, and the target's own layer | Transparent, weapon, spell, water, trigger, trap, non-collidable, invisible wall, large clutter |
| Anything else | Most likely what the collision layer `L_LOS` of `Skyrim.esm` lists. It also lists weapon, spell, and trap | |

Example: an object 100 units high stands at Z 0. The rays go to 75, 50, and 25. A wall 60 high hides
only the two lower points, so the object is seen.

### An NPC as viewer

The target must be an actor, and the viewer must be near enough to the player for full AI. "Seen"
means that the target is within 95° to each side of the direction the NPC faces, and that a clear
line goes to a point of its body. The detection level does not matter, so an NPC can "see" a target
that it has not detected.

The game keeps the last result. Up to 1 s old it is used as it is. From 1 to 2 s it still answers,
and a new one is asked for. Over 2 s the target counts as not seen until a new result comes.

`HasLOS` writes two errors to the script log: "Cannot request LOS to a None object" and "Non-player
actors cannot request LOS to a non-actor".

### How often a pair is checked

The registrations form a list that goes round, and each frame starts where the last one stopped. A
frame ends after one real check of a pair, with its up to three rays, or after one full pass. A
cheap refusal does not use up the check:

- a missing viewer or target;
- a target outside the player's view;
- an NPC viewer with a target that is no actor.

Example: 10 pairs all need rays. Each pair is checked in every 10th frame.

### Events and the end of a registration

- **Full registration.** The first check always sends an event, gain or lost. For an NPC the first
  one can be "lost" because no result exists yet, most likely with a "gain" soon after.
- **Single gain and single lost.** The event comes at the first check when the state is already
  true. Then the registration ends.
- **The same receiver and pair twice** make no second entry. Only the kind is replaced. The last
  state stays, so no event is repeated.
- While the viewer or the target is unloaded, there is no check and no event. The entry stays.
- Death does not remove an entry. No step is known that removes it when the viewer or the target is
  deleted.
- An entry ends when its receiver is deleted or its magic effect ends.

## Tracked stats

`OnTrackedStatsEvent(asStat, aiStatValue)` does not come for every
[stat](../progression/statistics.md). The place in the game that raises a stat decides whether the
event is sent, and this is fixed for each stat. These send it:

- Locations Discovered, Dungeons Cleared, Most Gold Carried, Skill Increases, Skill Books Read,
  Level Increases;
- Quests Completed, Misc Objectives Completed;
- Dragon Souls Collected, Words Of Power Learned, Shouts Learned, Shouts Mastered;
- Magic Items Made, Weapons Made, Armor Made, Potions Mixed, Poisons Mixed, StalhrimItemsCrafted;
- Locks Picked, Pockets Picked;
- the bounty of each hold and of the Tribal Orcs;
- Solstheim Locations Discovered.

The Creation Kit wiki lists 27 of them
([OnTrackedStatsEvent](https://ck.uesp.net/wiki/OnTrackedStatsEvent_-_Form)). Its list lacks
Solstheim Locations Discovered, Potions Mixed, Poisons Mixed, and StalhrimItemsCrafted.

Examples of stats that never send it: Food Eaten, Books Read, Chests Looted, Times Jailed, Training
Sessions, Barters, Spells Learned, Souls Trapped, Murders, Assaults, Horses Stolen, Sneak Attacks,
Gold Found, Items Stolen, Weapons Improved, Armor Improved, Days Passed.

- The value is the new total, with two exceptions. `Level Increases` gives the new level.
  `Skill Increases` most likely gives the new level of that skill.
- A bounty sends the event only when it goes up.
- `Game.IncrementStat` changes the value and never sends the event, for any stat.

Example: `Game.IncrementStat("Locks Picked")` adds 1, and no script hears it. A lock that the player
picks adds 1 and sends the event.

## Sleep

`OnSleepStart(afSleepStartTime, afDesiredSleepEndTime)` comes when the player accepts the hours,
[before any time passes](../world/sleep-wait.md#passing-time). The times are in game days passed.
The start is the time now, and the wished end is now plus the hours divided by 24.
`OnSleepStop(abInterrupted)` comes at the finish. A sleep of 0 hours and a wait send no
`OnSleepStart`.

## What a save keeps

A save keeps the registrations for updates, game-time updates, line of sight, sleep, tracked stats,
inventory filters, and animation events. All come back after a load. A line of sight entry keeps its
last state, so a load repeats no event.
