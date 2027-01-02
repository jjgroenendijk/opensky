---
type: Game Behaviour
title: Bleedout
description: How a hurt actor goes down in plain bleedout or as an essential actor, how it stands up, the bleedout camera, and what happens when the player dies.
tags: [engine, actors, combat, camera]
---

# Bleedout

An actor in bleedout kneels or lies on the ground. There are two states that look alike and follow
different rules: plain bleedout, and a down state for an essential actor. (The Creation Kit wiki
names the threshold on its [Class](https://ck.uesp.net/wiki/Class) page.)

| | Plain bleedout | Essential actor down |
| --- | --- | --- |
| Who | Any actor that is not essential, also a protected one | An essential actor, the player too when essential |
| When | A hit leaves `Health` above 0 but low enough (below) | `Health` would reach 0, not at the threshold |
| Never | The player, or a dead, sitting, sleeping, unloaded, or reanimated actor | An unconscious or restrained actor: its `Health` is set to 30% of its base value instead |
| The fight | Goes on. It stays on its foes' target lists | Its combat stops, and it [leaves the lists](../combat/detection-dialogue.md#when-a-group-drops-a-target) |
| Potions | [Healing potions](../combat/npc-potions.md) work | It can use no item |
| Attack, block, cast | Ordered, but a human body does nothing | No |
| Flight | The flee test does not name this state | It counts as fleeing but lies still |
| Movement | It crawls and turns | None |
| Death | At 0 `Health` it dies, and the last attacker is the killer. A protected one: see below | It cannot be killed |

A protected actor whose `Health` reaches 0 goes down like an essential one, unless the player dealt
the last blow: then it dies (UESP "Skyrim:Protected NPCs"). A script's `SetEssential` or
`SetProtected` wins over the base flag. The scripts of an actor get `OnEnterBleedout()` once at the
start of either state. A protected actor that goes from plain bleedout to the down state gets no
second event and no second clip. `SetNoBleedoutRecovery(true)` stops the recovery from both states
until a script clears it: the timer does not count, and healing does not end the state. A hit to 0
`Health` still kills an actor in plain bleedout. The sources for the events are the Creation Kit
wiki pages [OnEnterBleedout](https://ck.uesp.net/wiki/OnEnterBleedout_-_Actor) and
[StartDeferredKill](https://ck.uesp.net/wiki/StartDeferredKill_-_Actor).

Going down performs the action of the default object Bleedout Start, whose idle sends
`bleedOutStart`. Standing up performs Bleedout Stop, whose idle sends `bleedOutStop`.

## The threshold

The threshold also sets how fast `Health` comes back. It is in health points:

- with `ACBS` flag `0x40000`: the signed `ACBS` bleedout override, a plain number of points. 396
  vanilla records use it: 387 have 0, which means never, and 9 have 50;
- otherwise: the class's bleedout default times the actor's permanent maximum Health. An NPC
  with no class uses `fBleedoutDefault`, 0.20 by default; `Skyrim.esm` sets 0.15.

Example: a class default of 0.1 and 300 maximum `Health` give a threshold of 30 points.

| Class value | Vanilla classes | `NPC_` records |
| --- | --- | --- |
| 0.1 | 131 | 5,703 |
| 0.25 | 10 | 340 |
| 0 (never) | 16 | 361 |
| 0.5 | 1 | 41 |
| 0.01 | 1 | 17 |

The classes with 0 are dragon priest, falmer, falmer shaman, dragon, frostbite spider, dwarven
centurion, dwarven sphere, dwarven spider, giant, mudcrab, bear, horse, gargoyle, Miraak, seeker,
and ash guardian.

## Plain bleedout

The time down is `(threshold - health) / threshold * fBleedoutRate`, with `fBleedoutRate` 15 s. The
state starts only when that time is at least `fBleedoutMin`
(5 s). So `Health` must be at or below two thirds of the threshold, and the time is 5 to 15 s. A
chance test comes first, but its built-in value of 1.0 always passes and `Skyrim.esm` does not
change it.

The time is set once, at the start, and runs in game time. A new hit does not start it again or make
it longer; it only changes who counts as the last attacker. A fall to the Middle-high
[level](../ai/ai-process-levels.md) changes nothing. Below that level the timer is lost, and the
next update ends the state.

Example: a bandit with 100 `Health` and the class value 0.1 has a threshold of 10. It goes down when
a hit leaves it with more than 0 and at most 6.67 `Health`.

It ends in one of these ways:

- The time runs out. The NPC stands up with the `Health` it has.
- Healing brings its `Health` up to the threshold. Less healing does not end it.
- A hit brings its `Health` to 0, and it dies. A protected actor goes to the down state instead,
  unless the player gave the blow.

What a player sees on a human body: going down breaks off a running swing or cast. The NPC crawls at
20 units a second forward, 16.5 back, and 22 sideways, and walk and run are the same. Attack, block,
and spell orders do nothing. It can still be hit, but it does not stagger, draw, or sheathe. The
player has special kill moves for a target in bleedout. Other creatures were not checked.

## Essential actor down

`Health` comes back at `threshold / fBleedoutRate` points each second. `fBleedoutRate` is 15, so
that is the number of seconds to refill to the threshold. These change the rate:

- In combat it is multiplied by the actor's combat health regeneration value. A value of 0 counts as
  0.75.
- Perks for health regeneration, and `HealRateMult` divided by 100, multiply it too.
- An essential or protected NPC out of combat gets 5 points a second more, a number built into the
  program. Nothing multiplies it, and the NPC gets it
  [when it stands](../progression/actor-value-store.md#regeneration) too. The player never does.

`Health` while down is never below -30, which is built in.

The actor stands up when its `Health` rises and is then 1 or more. An NPC also stands at once when
it leaves the [High level](../ai/ai-process-levels.md) or unloads. An NPC can also stand up earlier,
by a timer of `fEssentialDeathTime` (20 s in `Skyrim.esm`). It gets the timer only when it was
fighting the player, or was hostile to the player, as it went down. When the timer ends, its own
combat stops. A hostile NPC can start the fight again a second or two later.

| How the actor stands up | `Health` after that |
| --- | --- |
| The timer of an NPC ends | Full |
| `Health` reaches 1 while the timer runs. The timer is cleared and its own combat stops | Full |
| `Health` reaches 1 without a timer | About 1. It then rises at the normal rate |
| The NPC goes to a lower level or unloads | Full |

A [dragon grab](../world/dragon-grab.md) puts an NPC down with full `Health`. Without the timer,
nothing rises, so it lies there until it is hurt and recovers, or leaves the High level.

A protected NPC that is down follows the same rules.

Example: a player with 300 maximum `Health` has a threshold of 30, so 2 points come back each
second. From -9 to 1 takes 5 seconds out of combat.

Example: an essential bandit has the override flag with the value 0, so its threshold is 0. A blow
puts it at -30.

- In a fight with the player no points come back. It lies at -30 until the timer ends, and stands up
  with all its `Health`.
- Out of combat only the 5 points a second come back. It stands up after about 6 seconds with 1 or
  2 points.

`fBleedoutRecover` is 0.05, but no code reads it.

## Deferred kills and teammates

`StartDeferredKill` holds a death until `EndDeferredKill`. A death tried during the hold then comes
at once, also after healing, with the player as the killer ([mounts](../world/mount-death.md) too).

When a teammate goes down, the HUD shows its name and `sEssentialCharacterDown`.

## Player death

At zero health an essential player kneels in bleedout:

1. The current action stops, and the player counts as down.
2. `bleedOutStart` goes to both graphs of the player. In third person a fall clip plays, then the
   kneeling state, with `iState` 5. The first-person graph has a bleedout state, but no tag for
   `iState`. The game writes no graph variable for this.
3. `OnEnterBleedout` is sent.
4. Health starts to come back.
5. The camera goes to a special third-person view, also from first person, and the HUD shows
   `sBleedingOutMessage`.

While the player is down, the controls for activate, change of view, and jump are off; they come
back as they were. World time runs at 0.8 of its speed, for the player too, and starts and ends with
no fade. The sound `MAGShoutSlowTimeActiveLP` loops. No other sound is made quieter.

When health is back to 1 or more, or a script restores it, the normal state returns. `bleedOutStop`
is sent, unless the player lies as a ragdoll. The camera [goes back](#the-bleedout-camera) to the
old view. When the body loads while the player is already down, `bleedOutStart` is sent again.

Hits on the kneeling player are multiplied by `fCombatPlayerBleedoutHealthDamageMult`. It is 0 in
`Skyrim.esm`, so they do nothing.

Any other player dies: every control locks, the HUD shows `sMiscPlayerDeadMessage`, and
`fPlayerDeathReloadTime` seconds later the newest save loads. With no save, a message box offers
`sMiscPlayerDeadLoadOption` and `sMiscPlayerDeadMenuOption`.

## The bleedout camera

The same camera shows a player that is down and a player that died.

| Point | Behaviour |
| --- | --- |
| What it looks at | The live place of the bone `NPC Pelvis [Pelv]` of the third-person body. Without that bone: the player's position plus its height |
| Distance and angle | 200 units, looking down 30 degrees |
| First side | Random over the full circle |
| Test | Each frame a ball of radius 5 moves from the pelvis to the camera place. The side is also blocked when the camera would be inside an actor |
| A blocked side | The camera turns on by about 116.6 degrees. A quarter turn was meant, but the number 90 is used as radians. So the tries are the first side, then +116.6, +233.2, and +349.8 degrees |
| All four blocked | It keeps the last side and moves in to the point of the hit |
| Mouse | No effect |
| Start | A cut, with no glide |
| End | 0.5 s of real time at an even speed. The position moves in a straight line and the rotation along the shortest arc, toward the live view of the earlier camera |
| A kill cam or VATS camera is on | The bleedout camera waits beneath it |

Example: the first side is 10 degrees and a wall is there. The next tries are 126.6, 243.2, and
359.8 degrees.
