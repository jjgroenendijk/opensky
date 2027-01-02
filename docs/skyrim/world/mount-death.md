---
type: Game Behaviour
title: Death while getting on or off a mount
description: Why an actor that gets on or off a mount cannot die for a few seconds, what ends the wait, and who counts as the killer.
tags: [game, actors, riding, combat]
---

# Death while getting on or off a mount

An actor that [gets on or off a mount](riding.md#mounting-and-dismounting) cannot die until it is
done. The same holds for the mount. The wait holds back every death: damage to 0 Health, magic, the
kill command, and the scripts `Kill` and `KillSilent`. It exists only for actors at the High and
Middle-high [process levels](../ai/ai-process-levels.md).

## When the wait starts

It starts on the rider and on the mount together:

- for the player, when the player activates the mount;
- for an NPC, when its walk to the horse begins, so an NPC that still walks is protected too;
- for both, again at the start of getting off.

## During the wait

- A kill only leaves the note "a death was tried". `IsDead` stays false. `OnDying` and `OnDeath` are
  not sent, the body does not fall, and nothing ends its combat or its package.
- The actor goes on. It walks, fights, plays its clip, and can be hit again.
- Health is not held. After damage it is 0 or less, and more hits lower it. After a kill command or
  a script `Kill` it keeps its old value.
- Healing does not remove the note.
- [Plain bleedout](../physics/bleedout.md) cannot start.

## What ends the wait

The first of these ends it:

- The rider is seated, or is off. This is also the event `MountEnd` or `DismountEnd`.
- Getting on fails.
- 8 seconds pass. Each actor has its own timer. For an NPC on a flying mount it is 45 seconds. The
  timer does not run in the air.
- A [backup timer](riding.md#time-limits) takes the rider off: 15 seconds, or 3 for a player whose
  dismount clip has not started.
- The actor unloads, drops below the Middle-high level, is disabled, or is reset.

A fight that stops an NPC's walk to its horse does not end the wait. Then the timer does.

## What happens then

When a death was tried, the game asks for it again, in the same frame or the next. The request has
damage 0, is not silent, and names **the player as the killer**, whoever the real killer was.
`OnDying` and `OnDeath` follow in the normal way.

| Actor | Result |
| --- | --- |
| Normal | Dies |
| Essential | Goes into essential bleedout |
| Protected | Dies, also when an NPC gave the blow, because the player now counts as the killer |
| Invulnerable | A script `Kill` was refused at once, as always |
| Child, but not the player | Is not killed |

- When no death was tried, nothing happens at the end. A Health of 0 or less then kills by the
  normal rules.
- A `KillSilent` loses its silence, and the force of the real blow is lost.
- When both actors end their wait in one step, the rider comes first and the mount second. A dead
  mount drops its rider as a ragdoll. A dead rider [comes off at once](riding.md#off-at-once).
- A script's own hold, `StartDeferredKill`, is stronger. When it still holds the actor, the end of
  the mount wait does nothing.

Example: a bandit shoots the horse of a traveller who is getting on. Its Health falls below 0, and
the clip plays on. About two seconds later the traveller is seated and the wait ends. The horse dies
then, with the player as its killer, and the traveller falls off as a ragdoll.
