---
type: Subsystem
title: Dragon riding
description: How the player rides a dragon - the orders its keys give, the lock on a target,
  and which spells the rider may cast.
tags: [engine, actors, riding]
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
<https://en.uesp.net/wiki/Skyrim:Controls>). It steps through the living actors within 60° of
the view, left to right, and wraps round. Switching ends an attack. [INFO] The 60° cone is
OpenSky's.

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
the teleport. The flight starts at once, or one step later when the player is more than 64
units (flat) from the stored point. It ends when the dragon comes within 512 units (flat) of the
destination and says its `FlyingMountDestinationReached` line, when the player gives the
attack order, or when riding is reset. Starting it resets the dragon's AI, which ends a fight
already running, and the dragon starts none during the flight. Getting off also ends the
dragon's combat.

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
(`DLC2DRAllowedSpells`) and `FMNS` (`DLC2DRRestrictedSpells`). How the game uses them is not
known yet, so OpenSky's rule follows the UESP list and its note "Area of effect spells or
summons cannot be used". It refuses:

- a spell with target-location delivery, such as a rune;
- a summon, reanimation, bound weapon, hazard, cloak, telekinesis, detect life, guide, or
  invisibility effect;
- a self-delivered hostile effect with an area, such as Fire Storm.

Aimed spells, wards, healing, and light pass. Candlelight and Magelight are on the UESP list.
