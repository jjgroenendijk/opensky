---
type: Subsystem
title: Combat assist
description: How OpenSky builds melee magnetism, NPC attack tracking, projectile auto-aim, and the flying-mount lock.
tags: [engine, combat, projectiles, ai, input]
---

# Combat assist

The game's rules are on [the Skyrim page](../../skyrim/combat/assist.md).
This page says how OpenSky builds each rule.

## In OpenSky

- Melee magnetism runs each frame the player moves on foot. The target is the nearest living
  actor the view ray passes through, up to 750 units away and not behind a wall. With no actor
  there, it is the object the crosshair can activate. The target's travel is read from its
  place in this frame and the one before.
- An NPC that starts a melee attack turns to its aim each step until the attack's follow-through
  ends. The aim is the target's place at the last refresh, on the game's two timers. Outside the
  band the 0.25 second timer is used.
- A player shot turns by the largest angle of the table toward a target picked from the hostile
  living actors in combat without the player's mount. The window is 0.03 of the screen width to each
  side and 0.03 of its height up and down.
- The lock on a ridden dragon gathers the living actors in range when Jump is pressed, locks
  the first, and keeps the list. When the target drops, the lock moves to the next actor of the
  list that still lives, and wraps round. A press with no actor in range shows a notification.

`openskycli game state assist` shows each attacker's `attackTracks` entry with its `aim` and the
count of `refreshes`, and `autoAim`, the target the last player shot turned toward.
`magnetism` shows the switch (`enabled`), whether the last frame turned the view (`turning`), and
the `target`, `heading`, and `pitch` of the last turn, in radians.
`state mount` shows `lockedTarget` and `lockCandidates`, the stored list in its order.

- The launcher's "Dragon target lock toggles" switch is the toggle option. With it off, a press
  of Jump locks the first actor in range, and the lock ends when Jump comes up. `state mount`
  shows it as `lockIsToggle`, and `debug setting world.flyingMountLockToggle=off` turns it off
  for a run.
- The launcher's "Melee magnetism" switch turns the rule off, and
  `debug setting world.meleeMagnetism=off` does it for a run.
- [INFO] The signs of the strafe term and the target term are OpenSky's. Both turn the view
  toward the target: a strafe to the right, and a target that moves to the left, turn the view
  to the left. The game's sign convention for the heading and the strafe input was not read.
- [INFO] The look input is the angle the pointer turned the view in this frame. The turning
  speed in its scale is 2π radians a second, the general actor turn speed. Example: at 60
  frames a second the pitch of a look at an actor grows by 10 × 2 / 60, one third.
- [INFO] The look term does not fade with distance. It stops at 750 units, where the strafe term's
  fade reaches 0.
- [INFO] An object counts as a target only when the crosshair can activate it.
- [INFO] The order of the lock's candidates is OpenSky's: nearest to the centre of the range
  first. The game's order was not read.
- [INFO] A lock that moves to the next candidate ends the attack order, as Switch Target does.
  What the game does with the order was not read.
- [INFO] The text of the notification, "No target in range.", is OpenSky's. No game setting
  with this message was found in the plugins.
