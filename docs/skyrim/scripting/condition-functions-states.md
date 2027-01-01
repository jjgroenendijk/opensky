---
type: Game Behaviour
title: Condition functions on actor states
description: What the condition functions answer for rest and furniture, the current procedure, knock states, sneaking and sprinting, bumps, feeding, shouts, and hand items.
tags: [engine, conditions, runtime, actor]
---

# Condition functions on actor states

This page continues [condition functions](condition-functions.md) and [condition functions on world
state](condition-functions-world.md). The number after a name is the index stored in the plugin. A
non-actor answers 0 where the text gives no other value. "The High level" is the fullest [AI process
level](../ai/ai-process-levels.md), for actors near the player.

## Rest and furniture

`GetSleeping` (49) follows the phase of a rest in a bed. The player and NPCs use the same rule.

| Phase of a rest | `GetSleeping` |
| --- | --- |
| Walking to the bed; putting the weapon away at the bed | 0 |
| The enter animation is loading, then playing | 2 |
| Lying, from the animation event `idleBedSleeping` | 3 |
| The get-up is accepted, then the get-up plays | 4 |
| From the event `idleBedGetUp` or `idleSleepGetUp` | 0 |

- 1 is the answer only when the animation graph refused the enter event at once. Then it stays 1
  ([stuck on the way](../world/furniture.md#stuck-on-the-way-on-or-off)). While the enter animation
  loads, the answer is 2.
- `GetSitting` (159) has the same phases on a chair. 3 starts at `idleChairSitting`, and 0 starts at
  `idleChairGetUp`.
- The two do not mix. `GetSitting` is 0 in a bed, and `GetSleeping` is 0 in a chair.
- When the place is taken meanwhile, the answer goes back to 0.
- When the enter or exit hangs, the answer stays 2 or 4 for 15 seconds. Then the actor is taken off
  at once and the answer is 0.
- An actor put on the furniture without 3D gets 3 directly.
- The state is cleared to 0 when the actor drops to the two lowest AI levels. At the level just
  below High, a full 3 is kept, and a 1, 2, or 4 becomes an instant exit.
- A kill takes the actor off its furniture, so a dead actor answers 0.
- The scripts' `GetSleepState` and `GetSitState` give the same numbers.

### Quick and instant exits

`IsExitingInstant` (637) and `IsExitingInteractionQuick` (703) are true only for the instant in
which the game picks the exit animation. The marks are cleared in the same step. So they work in the
conditions of idles, and a script does not see them.

- **Quick exit.** On furniture there is one case: a seated living actor is attacked. The player
  counts too.
- **Combat or an alarm without a hit.** The NPC uses the normal get-up, not the quick one.
- **Instant exit:**
  - the actor is disabled, moved, teleported, or resurrected;
  - it is knocked down, paralysed, or killed;
  - it leaves the near AI levels;
  - its furniture is gone;
  - an enter or exit has hung for 15 seconds;
  - the animation graph refuses a normal exit or an instant entry, but not a normal entry;
  - a get-up is asked for away from the High level, or the player travels fast from a seat. During a
    wait or a sleep a High actor stays on its seat, and gets up after it with the normal exit.
- **Normal exit.** The player leaves a chair by a key: both answer 0.
- **Quick entry.** `IsEnteringInteractionQuick` (631) is true only while the game puts an actor
  straight onto furniture at a load or an arrival, or straight onto a mount.
- **Mounts** use the same marks: normal, quick, or instant.
- Far actors answer 0.

## The current procedure

`GetCurrentAIProcedure` (143) answers the step of an old step list of the engine. It is not a number
for the Creation Kit procedure. The function reads the override package when the actor has one, else
the current package, and the step that package stands at.

Every package made in the Creation Kit counts as one custom step. So all its procedures give the
same two answers, whether they are Travel, Sit, Sleep, Sandbox, Eat, Patrol, Follow, Escort, Wait,
Guard, Find, ForceGreet, Say, UseMagic, UseWeapon, Hover, Orbit, or another one:

- **-1** while the package's procedure tree runs;
- **17** once the whole tree has finished.

Example: a Travel that still walks is -1, and 17 once the actor has arrived. A Sit is 17 when the
actor sits, because the procedure is done then. A Sleep can finish too: its step succeeds when the
actor is in the bed. A Sandbox and a Patrol that repeats do not finish,
so they stay -1.

| Actor | Answer |
| --- | --- |
| No AI data, or no package | 0 |
| In a scene package | -1 while it runs, 17 when its steps are done |
| First frame of a fight | As just before the fight: -1, or 17 when the package was already done |
| Later in a fight | -1 while the package's tree is not finished, see below |
| Talking with the player | Its own package stays, so -1 |
| The stay of at most 5 seconds after a talk, a hello, a comment on the player, or a topic that a script forces | 11, then 17 when done |
| Dying | The package stays, so -1 or 17 |
| Dead, when the kill is finished | 0: the package is removed |
| The player | 0, unless a package drives the player |

In a fight the package is kept, and it can be picked again, but it is not carried out. So the answer
stays -1 for the whole fight, for a fighter with a weapon and for a mage alike. It is the same -1 as
before the fight, so it does not show that an NPC fights. What an NPC answers whose package was
already done was not tested; the step stays, so it is most likely 17. A start by a script gives the
same as detection or a hit. The start of combat removes a package that the game made itself, such as
the talk or watching package, but not one that chases a criminal or raises an alarm. In combat, 0 is
possible only for an NPC with no package at all, or with a package made by the game that stays and
is in its walking step.

Example: a bandit that has just appeared answers 21, "get up". It keeps 21 for a moment when its
fight starts, and then answers -1 while it fights.

The packages that the game makes itself give the other numbers:

| Answer | Step |
| --- | --- |
| 0, 1, 2, 3 | travel, activate, acquire, wait |
| 4, 5 | dialogue, greet |
| 6 | examine a dead body |
| 7, 8 | wander, sleep |
| 9 | watch a fight |
| 10, 11, 12 | eat, follow, escort |
| 14, 15, 16 | alarm, pursue, flee |
| 17 | done |
| 18, 19, 20 | yield, travel to a target, create a follow |
| 21, 22, 23 | get up, mount, dismount |
| 24 | do nothing |
| 27, 28 | accompany, use an item at a place |
| 29 | vampire feed |
| 30, 31 | wait in ambush, swim to the surface |
| 32, 33 | wait for a spell, choose a cast |
| 34, 35, 36 | flee out of combat, take off worn things, search |
| 37, 39, 40 | clear a mount, avoid a reference, unequip armour |
| 41, 42 | patrol, use weapon |
| 43, 44 | dialogue activate, guard |
| 45, 46 | old sandbox choosing, idle marker |
| 47, 48, 49 | take an item back, sit, movement blocked |
| 50 | cannibal feed |
| -1 | all other steps, such as a bump reaction or a trespass warning |

- An actor without a package cannot be told apart from step 0, "travel".
- Far actors still answer, because the step is stored data.
- The one vanilla use, the idle `CheckCorpse`, asks for 6. It needs an NPC that found a dead body
  and reached it. The game's own reaction gives 0 on the walk there, 6 while the NPC examines the
  body, and then 17. An NPC with its own dead-body override package runs that one instead, so it
  answers -1 or 17, never 6.

## Knock state, recoil, stagger, and bleedout

`GetKnockedStateEnum` (725) follows a [knockdown](../physics/ragdoll.md#knockdown). A non-actor
answers -1.

| Answer | Meaning |
| --- | --- |
| 0 | Normal, the value of a standing actor |
| 2 | The first moment of a knockdown, until the ragdoll takes over |
| 1 | Lying after a knockdown. The 15 second limit counts from here |
| 3 | Lying from paralysis, set at once |
| 4 | A step before 3. Nothing was found that sets it |
| 5 | Getting up has begun; the ragdoll blends to the animation |
| 6 | The get-up animation plays, from `GetUpStart` |

- It goes from 6 to 0 when the clip sends `GetUpEnd`, in the same or the next frame. It also becomes
  0 when the actor is reset or resurrected, and when it drops to the Middle-high level. Whether a
  direct drop to the two lowest levels clears it is `[unknown]`.
- Paralysis starts only from 0 or 6.
- Death writes no number. An actor that died standing stays 0, also while its corpse is a ragdoll.
  One that died while down keeps its last value: 1 after a knockdown, 3 from paralysis. A 2 still
  becomes 1.
- A reanimated actor, before it counts as alive, keeps the value it died with.
- A corpse cannot start a normal get-up and cannot be put into a knock state.
- `GetKnockedState` (107) is 1 only for 3 and 4.

`IsRecoiling` (702) is 1 from the start of the recoil or large recoil animation, after a blow
bounces, until `recoilStop`. `IsStaggered` (701) is 1 from the moment the stagger is accepted until
`staggerStop`, or until a safety limit of 3 seconds. Both are the same for the player and NPCs.

`IsBleedingOut` (580) is 1 while an essential actor is down, and while an actor is in
[bleedout](../physics/ragdoll.md#bleedout), for the player and NPCs alike. It stays 1 when an actor
in bleedout starts to die, until the kill is finished. The script function of that name does not
have this last case. An actor that dies directly answers 0, and so does a corpse. An essential actor
that is down stands up when it drops below the High level.

## Sneaking, sprinting, and water

`IsSneaking` (286) is 1 when the sneak state is on, the actor does not swim, and it does not ride.
Outside combat, an NPC sneaks when one of these holds:

- its package has the "Always Sneak" flag;
- a script or another system forces it. [`StartSneaking`](papyrus-actor-natives.md#startsneaking)
  does not: its sneak ends at the next update;
- it is a teammate, the player sneaks, and the follower is free to copy the player.

In combat, the combat behaviour decides. Death clears the state, and so does a drop to the Low
level. A drop to Middle-low does not.

`IsSprinting` (568) is 1 when the actor's animation graph says that it sprints. The state is copied
from the graph in each update of the actor. Two decisions make an NPC sprint: [following the
player](../ai/package-schedules.md#a-follower-that-sprints), and [closing in on an
enemy](../combat/approach.md#sprint).

`IsInDangerousWater` (332) is 1 when both hold:

- At least 1 % of the actor's height is under water. The share is the water height minus the height
  of the actor's own position, its feet, divided by its standing height with scale. It is kept
  between 0 and 1.
- The water type of the cell the actor itself is in has the "causes damage" flag. That is the cell's
  own water type, else the worldspace's, else the default water. The cell of the player plays no
  part.

The water height is that of the water the actor is in, placed water included, else the cell's water
height, else the worldspace's. So a placed water object can make the actor wet, but the damage flag
still comes from the water type of the cell. The mark for "in water" is updated only for living
actors with a loaded body in an attached cell, in an update shorter than 900 seconds. All others keep
the last one with no time limit: after an unload, a detach, or a death. The save holds the mark, and
only a reset of the actor clears it. The water type is read at the call. An actor with no cell
answers 0.

`IsSneaking` and `IsSprinting` are not meant for a reference that is not an actor.

## The chosen spell

`IsCurrentSpell` compares its spell with the chosen spell of one casting source: 0 the left hand, 1
the right hand, 2 the voice, 3 the instant source. An equipped shout or power is kept somewhere
else, so it answers 0. Any other source, and a run-on that is no actor, answers 0 too.

Nothing in normal play fills source 2 or 3: no shout, power, script, potion, or enchantment does.
`EquipSpell` takes the sources 0 to 2, and 2 writes only the other place. A console command can fill
both. So the answer for them is always 0 without the console. The save holds all four. They are
cleared at a death, when the actor's body unloads, and at a reset; for the player only at a full
reset.

## Weight, player actions, and bumps

`IsOverEncumbered` (734): only the player can answer 1. Every NPC answers 0 always, and no NPC slows
down by this rule. The player answers 1 when the carried weight is above `CarryWeight`, after perks
change that limit. Equal is not enough. The player answers 0 while riding, and while a switch like
god mode is on.

`GetPlayerAction` (305) runs on the NPC that watches the player:

| Answer | Player action |
| --- | --- |
| 0 | none |
| 1, 2, 3 | swings a melee weapon, casts a spell not on himself, shoots a bow, crossbow, or staff |
| 4, 5, 6 | grabs an object, jumps, knocks over an object |
| 7, 8, 9 | stands on furniture, aims at the actor, destroys an object |
| 10, 11 | looks at a locked object of another owner, looks at an NPC while sneaking |
| 12, 13 | casts a self spell, shouts |
| 14 | bumped into the actor |

- The value is set only for the moment in which the NPC picks its reaction idle. Then it goes back
  to 0.
- Only 1, 2, and 3 pick an idle. One NPC plays it: the one that [comments on the
  act](../dialogue/player-comments.md#which-npc-reacts), so it is closer than 350 units.
- Nothing was found that records a jump, so 5 is never seen.
- 14 is set on a bump and cleared when the reaction starts.
- An actor below the High level answers 0.

`IsSmallBump` (274) asks whether the last touch was a small one. The touch mark is reset in each
movement update, so it lasts only during the bump and the choice of its idle. A bump is big when the
player sprints or the speed is at least 600. Only the player or the player's mount can bump. A small
bump needs 1 second of contact before the NPC reacts, and a big one needs none ([bump
reactions](../combat/bump-reactions.md)).

`GetLastBumpDirection` (642) is an angle in degrees, 0 to 360, clockwise from the NPC's facing to
the player. It is not a set of steps. It holds only while the bump idle is picked, and is 0 after
that.

## Feeding

`GetVampireFeed` (226) and `GetCannibal` (227) answer 1 only on the player, while the game drives
the player and the feeding package that a script's feed call started is the current one. An NPC and
the victim answer 0.

For both feeds:

- The movement input of the player is off, by the same lock as when a script makes the player
  AI-driven.
- A drawn weapon is sheathed first.
- The start of combat, or any step that removes packages made by the game, also ends the feed.

**The vampire feed** needs a living target.

- The camera: a first-person view is forced to third person at the closest zoom. The old view comes
  back at the end, only when it was forced.
- A target in a bed or bedroll: the player is put on an entry point of the bed, with its heading. It
  is the entry point the sleeper used to get in. A sleeper without one gives the entry point nearest
  to the player, in a straight 3D line, also when somebody uses it. With no usable entry point the
  feed ends at once. A player who gets farther than 40 units from the point during the feed is put
  back, and the clip is asked for again. The clip is `VampireFeedingBedLeft` or
  `VampireFeedingBedRight` in a bed, and `VampireFeedingBedRollLeft` or `VampireFeedingBedRollRight`
  at a bedroll.
- A standing victim: a paired front or back clip from `Dawnguard.esm` plays.
- No fitting clip: the idle `IdleVampireFeedFailsafe` plays the normal standing clip.
- The end: the feed ends when the current idle of the player is finished. The two standing feeds say
  so with the event `VampireFeedEnd`, and the bed, bedroll, and failsafe idles with `PickNewIdle`.
  `IdleStop` and `IdleFurnitureExit` do not end the feed. At the next AI update the package ends,
  control comes back, and the answer is 0, all in one step.
- The crime check: it passes when a living actor near the player detects the player, the victim
  included. Teammates and the player's summons do not count. Then the victim becomes angry with the
  player and picks its packages again. A victim in the "Vampire Feed No Crime" default faction skips
  the check. The check gives the player no bounty.

| How the feed ends | Crime check |
| --- | --- |
| The idle is finished | After control comes back |
| The bed, bedroll, or failsafe idle cannot start, or no idle fits | At the next AI update, after control comes back |
| The paired clip on a standing victim cannot start | At that moment, before control comes back |
| A fight starts | No |
| The victim is dead, disabled, deleted, or not loaded | No |
| The bed has no usable entry point | No |

The bounty for a feed in a bed comes from the quest `DLC1VampireFeedBystander`, which the feeding
perk of `Dawnguard.esm` starts just before the feed. The quest looks for up to 8 bystanders within
2,000 units with relationship rank 0 or less. When one of them detects the player, the crime faction
of the victim sends an assault alarm. It does not look at how the feed ends.

**The cannibal feed** needs a target that is dead and was not eaten before.

- The camera is not touched.
- The clip is `IdleCannibalFeedStanding` or `IdleCannibalFeedCrouching`, by the height of the body.
- The end: the clip starts, and the body is marked as eaten. At the next AI update the package ends.
  So the answer goes back to 0 about one update after the clip starts, and the clip plays on after
  that.

## Shouts and hand items

`GetCurrentShoutVariation` (676) is -1 for none, and 0, 1, or 2 for the first, second, and third
word.

- It is set when the shout begins. For the player it rises while the key is held, at `fShoutTime1`
  and `fShoutTime2`. An NPC gets its word count at the start.
- It goes back to -1 when the shout ends or fails, after 8 seconds, or at death.
- An actor below the High level answers -1.

`GetIsUsedItemType` (247) keeps nothing. It looks at the kind of the reference it runs on, which is
the used thing in the condition of an idle. So it has no duration, and it does not matter who the
user is.

`GetReplacedItemType` (664) takes the hand as its parameter: 0 left, 1 right.

- It is written when a hand item changes while the weapon is out. It holds the type the hand had
  before. Only the first change counts.
- It uses the numbers of `GetEquippedItemType`, which are the graph's hand type numbers: 0 nothing,
  1 to 8 weapons, 9 spell, 10 shield, 11 torch, 12 crossbow.
- It is cleared to -1 when the animation of the equip change is sent.
- The voice and instant sources, and an actor below the High level, answer -1. A non-actor answers
  0.
