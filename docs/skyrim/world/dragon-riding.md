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
| Jump | Lock the nearest actor in range, or unlock the one locked |
| Sneak | Attack the locked target, or stop |
| Use | In the air: land, or call the landing off. On the ground: dismount |
| Hotkey 1 and 2 | Switch Target: the next actor to the left or the right |

Switch Target uses the favourites hotkeys 1 and 2 (UESP "Skyrim:Controls",
<https://en.uesp.net/wiki/Skyrim:Controls>). It steps through the living actors in view, left to
right, and wraps round. Switching ends an attack.

Locking a target starts no fight. The attack order asks the dragon to start combat with the
locked target through the same check as any actor's combat start, with the ridden-mount gate
of race flags 2 `0x10` ([race data](../formats/race-data.md)). When the target already is the
dragon's combat target, or the check passes, the dragon says its `FlyingMountAcceptTarget`
line and holds that target as a fixed choice. When the check refuses, it says
`FlyingMountRejectTarget`. The fixed choice lasts while the actor is still one of the combat
group's targets. When the target dies, the group's normal target choice takes over, so the
dragon goes on to the next enemy. A hostile dragon that attacks or is seen starts combat the
normal way, and the ridden dragon fights it.

A ridden dragon runs its whole AI: it has no `ActorTypeHorse` keyword and no flags 2 `0x8`.

Choosing a fast-travel marker on the world map while riding starts a flight to it in place of
the teleport. The game keeps one world point for the player's flying mount, and the dragon's
normal flight package circles that point:

- When the player is within 64 units (flat) of the point, the trip starts at once, and the
  mount's AI resets.
- Otherwise the point moves to a fixed marker reference (by default Skyrim.esm `00039102`), at
  the player's height + 1000, and the mount's AI resets. The trip takes its next step when the
  player is within 700 units (flat) of the point. That step starts the flight and resets the
  mount's AI again.
- During the flight the point moves straight toward the destination, flat, by
  700 × frame time × a loading factor each frame, at most 6144. The factor is 1.5 when nothing
  waits to load, else 0.25 + 0.75 × (250 − n) / 250 for n queued references, n at most 250.
- When the point is more than 6144 units (flat) from the player, the game resets the mount's
  combat and AI and goes to a recovery step. The patrol marker moves to the point, at the
  player's height + 1000, and the mount's packages are evaluated again.
- In the recovery step the point moves toward the player at the same rate. It snaps to the
  player instead when the trip flag is set or the mount's graph says `Injured`. When the player
  is within 700 units (flat) of the point, the step ends and the mount's packages are evaluated
  again.
- During the trip the mount's own speed is capped at 700 × the loading factor, or at a fast cap
  of 1400. When the vertical part of the travel direction is above 0.25, the cap blends back
  toward the full speed.
- When the point comes within 512 units (flat) of the destination, the trip ends: the
  travelling state clears, the dragon says its `FlyingMountDestinationReached` line, and the
  point jumps to the destination. The dragon goes on circling it with its flight package.

The destination is the position of the reference the trip goes to. A second marker follows
the destination only when an INI switch for fast-travel cruising is on; it is off by default.
The trip never lands on its own. A land order cancels it, and picking a target ends it. Resetting
the riding also ends it. The dragon starts no fight during the flight. Getting off ends the
dragon's combat.

Worked example: the player orders a trip 10,000 units away with nothing loading. The point moves
700 × 1.5 = 1050 units a second, so the trip ends after about 9.0 s, when 512 units remain.

The dragon's order lines are `DIAL` subtypes in Dragonborn.esm (quest `DLC2TameDragon`, category
Favors, three `INFO`s each). The mount says them to the player:

| Code | Name | When |
| --- | --- | --- |
| `FMLX` | `FlyingMountLand` | A land order is accepted |
| `FMXL` | `FlyingMountCancelLand` | The player calls a landing off |
| `FMAT` | `FlyingMountAcceptTarget` | The picked target is the mount's target already, or it accepts it |
| `FMRT` | `FlyingMountRejectTarget` | The mount refuses the target |
| `FMNT` | `FlyingMountNoTarget` | The player tries to lock a target and no candidate exists |
| `FMDR` | `FlyingMountDestinationReached` | A fast-travel trip ends |

A land order works only in flight and while the land timer is 0. Use on the mount in the air, or
the land input, while a landing is requested calls the landing off: the dragon says `FMXL`, the
game shows "Cancelling your request to land", and the land timer starts at 3 s. While the timer
runs, a land order and another cancel are both ignored, with no message and no line. A land order
does not start the timer. The accepted order shows "Your dragon is searching for a place to
land". Resetting the riding sets the timer to 0.

A new target accepted during a trip, and the end of a trip, also call a landing off, silently:
no line, no message, and no timer. `FMNT` is not said for an attack order with no target lock.
When a locked target dies and no other target is found, the lock ends silently.

Without a target the dragon circles where it took off, 3,000 units out. Attacking, it circles the
target 1,500 units out. Every 6 seconds, when the target is within 3,500 units and within 90° of
its heading, it raises `shoutStart`, waits for the 1 s inhale, raises `shoutRelease`, and casts its
strongest shout when the graph sends `Voice_SpellFire_Event`. If the graph sends no event, the
shout casts 1 s into the exhale. The landing order shows `sTESVDLC2FlyingMountLandingMessage`, and
calling it off `sTESVDLC2FlyingMountCancelLandingMessage`. After
`Game.SetAllowFlyingMountLandingRequests(false)` the order is refused with
`sTESVDLC2FlyingMountCannotLandMessage`
(<https://ck.uesp.net/wiki/SetAllowFlyingMountLandingRequests_-_Game>). `IsOnFlyingMount` is 1
only while the ridden dragon is in the air.

The rider can shout and cast a readied spell, but not swing a weapon. A refused spell shows
`sTESVDLC2FlyingDragonNoCastMessage`. Two default objects name spell lists: `FMYS`
(`DLC2DRAllowedSpells`, 26 spells) and `FMNS` (`DLC2DRRestrictedSpells`, 28 spells). They apply
only while the player rides a flying mount, at the cast start and in the menus, in this order:

1. A spell in `FMYS` is allowed.
2. Otherwise a spell in `FMNS` is refused.
3. Otherwise a spell, power, lesser power, shout, staff enchantment, or scroll is refused unless
   it is aimed, with the notification.
4. Every other type is allowed.
