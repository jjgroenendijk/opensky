---
type: Game Behaviour
title: Dragon riding
description: How the player rides a dragon - the orders its keys give, the lock on a target, and which spells the rider may cast.
tags: [game, actors, riding]
---

# Dragon riding

The player can ride a tamed dragon. It flies by the rules in [dragon flight](dragon-flight.md),
and the rider gives it orders.

The rider does not steer (UESP "Skyrim:Dragon Riding",
<https://en.uesp.net/wiki/Skyrim:Dragon_Riding>). The keys are orders:

| Key | Order |
| --- | --- |
| Jump | [Lock](#the-target-lock) the nearest actor in range, or unlock the one locked |
| Sneak | Attack the locked target, or stop |
| Use | In the air: land, or call the landing off. On the ground: dismount |
| Hotkey 1 and 2 | Switch Target: hotkey 2 takes the next farther actor, hotkey 1 the next nearer one |

Switch Target uses the favourites hotkeys 1 and 2 (UESP "Skyrim:Controls",
<https://en.uesp.net/wiki/Skyrim:Controls>). Switching ends an attack.

Locking a target starts no fight. The attack order asks the dragon to start combat with the
locked target through the same check as any actor's combat start, with the ridden-mount gate
of race flags 2 `0x10` ([race data](../formats/race-data.md)). When the target already is the
dragon's combat target, or the check passes, the dragon says its `FlyingMountAcceptTarget`
line and holds that target as a fixed choice. When the check refuses, it says
`FlyingMountRejectTarget`. The fixed choice lasts while the actor is still one of the combat
group's targets. When the target dies, the group's normal target choice takes over, so the
dragon goes on to the next enemy. A hostile dragon that attacks or is seen starts combat the
normal way, and the ridden dragon fights it.

## The target lock

The game builds a list of actors once, when the lock is switched on. The centre is the dragon's
combat target, or the player when it has none. The list holds the actors within 7,500 units of the
centre, measured flat. It is sorted by the distance to the centre, height included, nearest first.
The lock takes the first valid actor.

Switch Target steps through this list, goes round at both ends, and skips actors that are not valid.
It asks for no view and no direction. It works only while a lock is on, and it does not build the
list again.

A valid target is all of these:

- not the player, not the ridden dragon, and not a child;
- not dead, not sitting, and not sleeping; a rider is valid;
- at the High [process level](../ai/ai-process-levels.md), in a cell that has finished loading.

Hostility and sight do not count, so friends and followers can be locked.

The target is tested in each frame, but not its distance. So a target that flies away stays locked.
When it is no longer valid, the lock moves to the next valid actor of the old list. When none is
left, it ends with no message. It also ends when the player presses the key again or gets off. An
INI switch makes the lock last only while the key is held.

A ridden dragon runs its whole AI: it has no `ActorTypeHorse` keyword and no flags 2 `0x8`.

## Circling and the orbit marker

A tamed dragon without an order circles the *orbit marker*, the reference
`DLC2TameDragonOrbitMarker` in `Dragonborn.esm`. It flies 2,000 units above the marker. The radius
is random between 3,000 and 8,000 units, drawn again for each lap.

The marker moves in these cases:

- The dragon is tamed, or the quest script lands it: the marker moves to the player.
- A landing is called off: it moves to the ground under the dragon.
- A map fast travel inside one worldspace, or the start of the visible flight: it moves to the
  destination.
- The quest scripts of `DLC2MQ06`, the fight with Miraak, and `DLC2MQ07`, the landing at the temple,
  move it to markers of their own.

A take-off does not move the marker. After an order the dragon goes
back to this marker, and not to the place where it left its path.

The quest `DLC2TameDragon` gives the ridden dragon three packages, in this order:

| Package | Needs | What the dragon does |
| --- | --- | --- |
| `DLC2TameDragonPatrolPlayerRiding` | An order waits | Flies to the *patrol marker*, `DLC2TameDragonPatrolMarker1`, again and again: radius 100, walk speed, combat ignored |
| `DLC2TameDragonFastTravelPlayerRiding` | The flight mark is on | Circles the orbit marker, radius 100, height 2,000 |
| `DLC2TameDragonOrbitPlayerRiding` | Neither | Circles the orbit marker, radius 3,000 to 8,000, height 2,000 |

## Waiting orders and the travel point

The game keeps one world point for the ridden dragon, the *travel point*. It loads cells round this
point, and not round the player.

One order can wait at a time, and a new order replaces it. `IsFlyingMountPatrolQueued` (732) is 1
while an order waits. `IsFlyingMountFastTravelling` (733) is 1 while the flight mark is on. Both are
one state of the whole game, so every run-on gives the same answer. Both can be 1 at once.

| Order | Waits? | 732 | 733 |
| --- | --- | --- | --- |
| Land | Yes | 1 at once | No change |
| Flight to a point | Only when the player is 64 units or more (flat) from the travel point | 1 at once, if it waits | 1 when it is carried out |
| Return to the travel point, given by the game | Yes | 1 at once | No change |
| Attack the locked target | No | No change | 0 |
| Lock, unlock, or change the target | No | No change | No change |

While an order waits:

1. The patrol marker moves once, when the order is given: to the flat place of the travel point, at
   the player's height + 1,000. It does not follow the point, and only a new waiting order moves it
   again. At its next AI update the dragon picks its packages again and flies to the marker at walk
   speed, 2,000. The speed cap holds only with the flight mark on, an injury, or a listed
   worldspace.
2. The travel point moves toward the player, whatever the dragon does: at $`700f`$ units per second,
   at most 6,144 units in one update. It jumps onto the player when the flight mark is on,
   when the dragon is injured, or in a worldspace of the list `DLC2TameDragonFastFlyingWorldspaces`.
3. When the player is less than 700 units (flat) from the travel point, the order is carried out and
   732 becomes 0. The test runs before the point moves in that update. Nothing else carries an order
   out: not the arrival at the marker, a package event, or a time limit.

Without an order the point moves too. Each update it takes its goal from the first row that fits,
and moves flat toward it at $`700f`$ units per second, at most 6,144 units in one update.
It takes the height of the goal at once.

| State | Goal |
| --- | --- |
| The point is [pinned](#the-speed-cap) | The player, at once |
| The dragon circles a loaded centre | The centre |
| It lands during combat, in a loaded cell | The landing place |
| Other combat, with a target on the ground in the same worldspace | The target |
| Anything else | The player |

After mounting, the point is at the player. In the update that carries an order out, the point
already follows the table again. A dragon that then flies straight to the patrol marker, out of
combat, is a pinned case, so the point jumps onto the player and the speed cap starts. The point
also jumps to the player when the player enters a cell that is not loaded.

The loading factor $`f`$ is 1.5 when nothing is loading at all. Else it is
$`0.25 + 0.75 \cdot (250 - n) / 250`$ for $`n`$ queued references, $`n`$ at most 250. So it is 1
when no reference is queued but other loading work still runs.

How an order is carried out, and what drops it:

- A land order ends the dragon's combat when it is given. When it is carried out, the player starts
  the landing dismount. Nothing happens when the dragon is on the ground or perched by then. The
  [test of the place](riding.md#the-test-before-the-player-gets-off) runs at that moment, beside the
  dragon in the air. When it fails, its sound plays and the order is gone. No test follows at the
  landing.
- A flight sets 733 to 1, and the dragon picks its packages again.
- A land order replaces a waiting flight, but it does not clear 733. Then 733 stays 1 until a
  cancel, an attack, or the end of the dismount.
- An attack on a new target clears a waiting flight and 733. It leaves a waiting land order. This
  also holds when the dragon refuses the attack. An attack on the target that the dragon already
  fights clears nothing.
- The game gives the return order when no order waits and the player is more than 6,144 units (flat)
  from the travel point. The dragon must fight a target that flies, or circle a loaded centre
  without a flight. Its combat ends too.
- The end of the dismount sets both functions to 0.

A save on a dragon follows [the rules of a horse](riding.md#saving-and-loading). After the load the
player is on the dragon at once, and the dragon still flies if it flew. The save also holds which
order waits, 733, whether the flight ends without its line, whether landing requests are allowed,
and the time left after a cancelled landing. It does not hold the travel point, which starts at the
player's place again. A load or a new game first clears all of this and allows landing.

Example: the point is at the centre of the circle, and the dragon flies on it 5,000 units away when
the player orders a landing. Nothing loads. The point moves $`700 \cdot 1.5 = 1{,}050`$ units a
second toward the dragon, and the dragon flies 2,000 a second toward the marker at the centre. They
close at up to 3,050 a second, so the landing starts after 1.4 s at the earliest. [likely] A dragon
that first has to turn needs about 2.5 s. If the two pass each other at more than 700 units, the
dragon turns at the marker and comes back, and the order waits for a later pass.

## Fast travel and the flight

Choosing a fast-travel marker on the map runs the normal fast travel, with its loading screen, and
733 does not change. The dragon arrives in the air above the destination ([travel on a
mount](mount-travel.md#fast-travel-on-a-dragon)). The game also has a visible flight to the
marker, but it is off by default, and the install does not turn it on.

So a flight in the vanilla game starts by itself, with no line, in two cases:

- A landing is called off.
- The dragon should circle a centre whose cell is not loaded, and no flight or fight is on.

During a flight the travel point sits on the player, and the [speed cap](#the-speed-cap) holds. The
rider can still order a landing or an attack.

The flight ends, and 733 becomes 0, when all of these hold: the cell of the centre is loaded, the
dragon follows its circling path, and the travel point is within 512 units (flat) of the centre.

Getting off ends the dragon's combat.

### The speed cap

The dragon's speed is capped while the travel point is *pinned* to the player. That is so in any of
these cases:

- in a worldspace of the list `DLC2TameDragonFastFlyingWorldspaces`, which holds only
  `DLC2ApocryphaWorld`
- while 733 is 1
- while the dragon is injured
- with no order waiting and no combat, on a straight flight or a landing
- with no order waiting, on a landing whose place is in a cell that is not loaded

The cap is $`c = 700f`$, with the loading factor $`f`$. In a worldspace of the list it is 1,400, and
the loading factor does not change it. With $`s = |\sin(\text{pitch})|`$ of the dragon's own pitch
and the wanted speed $`v`$ above the cap, the speed is:

- $`c`$ when $`s \le 0.25`$, about 14.5°
- $`c + (v - c) \cdot s`$ when $`s`$ is larger

Example: nothing loads, so $`c = 1{,}050`$. The dragon wants 2,000 and climbs at 30°, so
$`s = 0.5`$. It flies at $`1{,}050 + 950 \cdot 0.5 = 1{,}525`$.

## Order lines and landing

The dragon's order lines are `DIAL` subtypes in Dragonborn.esm (quest `DLC2TameDragon`, category
Favors, three `INFO`s each). The mount says them to the player:

| Code | Name | When |
| --- | --- | --- |
| `FMLX` | `FlyingMountLand` | A land order is accepted |
| `FMXL` | `FlyingMountCancelLand` | The player calls a landing off |
| `FMAT` | `FlyingMountAcceptTarget` | The picked target is the mount's target already, or it accepts it |
| `FMRT` | `FlyingMountRejectTarget` | The mount refuses the target |
| `FMNT` | `FlyingMountNoTarget` | The player tries to lock a target and no candidate exists |
| `FMDR` | `FlyingMountDestinationReached` | A visible flight from the map ends; a flight that starts by itself says nothing |

A land order works only in flight and while the land timer is 0. Use on the mount in the air, or
the land input, while a landing is requested calls the landing off: the dragon says `FMXL`, the
game shows "Cancelling your request to land", and the land timer starts at 3 s. While the timer
runs, a land order and another cancel are both ignored, with no message and no line. A land order
does not start the timer. The accepted order shows "Your dragon is searching for a place to
land". Resetting the riding sets the timer to 0.

`FMNT` is not said for an attack order with no target lock.
When a locked target dies, [the lock moves on](#the-target-lock) with no line.

Attacking, it circles the
target 1,500 units out. Every 6 seconds, when the target is within 3,500 units and within 90° of
its heading, it raises `shoutStart`, waits for the 1 s inhale, raises `shoutRelease`, and casts its
strongest shout when the graph sends `Voice_SpellFire_Event`. If the graph sends no event, the
shout casts 1 s into the exhale. The landing order shows `sTESVDLC2FlyingMountLandingMessage`, and
calling it off `sTESVDLC2FlyingMountCancelLandingMessage`. After
`Game.SetAllowFlyingMountLandingRequests(false)` the order is refused with
`sTESVDLC2FlyingMountCannotLandMessage`
(<https://ck.uesp.net/wiki/SetAllowFlyingMountLandingRequests_-_Game>). `IsOnFlyingMount` is 1
while the actor rides a mount whose race can fly, on the ground too.

The rider can shout and cast a readied spell, but not swing a weapon. A refused spell shows
`sTESVDLC2FlyingDragonNoCastMessage`. Two default objects name spell lists: `FMYS`
(`DLC2DRAllowedSpells`, 26 spells) and `FMNS` (`DLC2DRRestrictedSpells`, 28 spells). They apply
only while the player rides a flying mount, at the cast start and in the menus, in this order:

1. A spell in `FMYS` is allowed.
2. Otherwise a spell in `FMNS` is refused.
3. Otherwise a spell, power, lesser power, shout, staff enchantment, or scroll is refused unless
   it is aimed, with the notification.
4. Every other type is allowed.
