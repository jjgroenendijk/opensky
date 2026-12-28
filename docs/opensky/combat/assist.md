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

- Melee magnetism runs each frame the player moves on foot and a gamepad is on. The target is
  picked by the page's rules, with each actor's capsule as its body. The target's travel is read
  from its place in this frame and the one before.
- An NPC that starts a melee attack turns to its aim each step until the attack's follow-through
  ends. The aim is the target's place at the last refresh, on the game's two timers. Outside the
  band the 0.25 second timer is used.
- A player shot leaves the hand node and turns by the page's rules. OpenSky picks the target and
  casts the crosshair ray when the shot leaves, not each frame. The bounding sphere of an actor is
  taken from its capsule: the centre is the middle, and the radius is half the height.
- The shot uses the camera's heading and pitch as the character's, because the player character
  turns with the camera.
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
- [INFO] The order of the lock's candidates is OpenSky's: nearest to the centre of the range
  first. The game's order was not read.
- [INFO] A lock that moves to the next candidate ends the attack order, as Switch Target does.
  What the game does with the order was not read.
- [INFO] The text of the notification, "No target in range.", is OpenSky's. No game setting
  with this message was found in the plugins.
