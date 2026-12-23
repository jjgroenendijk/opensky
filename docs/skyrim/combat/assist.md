---
type: Game Behaviour
title: Combat assist
description: How the game helps an attack find its target - melee magnetism for the player, NPC attack tracking, the soft auto-aim of the player's projectiles, and the flying-mount lock.
tags: [engine, combat, projectiles, ai, input]
---

# Combat assist

The game gives the player's aim a small push toward a target: a turn toward the object under the
crosshair on foot, and a soft auto-aim for projectiles. NPCs keep facing their target while they
attack.

All values below are the ones that apply in play. Where `Skyrim.esm` overrides the program's
built-in default, the page gives the plugin value.

## Melee magnetism

While a gamepad is on, a rule turns the player toward the object under the crosshair. With a mouse
and a keyboard it does nothing. It does not run while the player sits, rides, or is in some locked
camera states. No test of the third person, of sneaking, or of an attack was found, so it acts in
all of them.

The target can be an actor or another object:

- **An actor** is hit by the crosshair line, up to the larger of the activation distance (180 units)
  and the reach of telekinesis. The weapon must be drawn.
- **An object** is only the present activation target, so it is at most 180 units away. No drawn
  weapon is needed. Containers, doors, trees, plants, and furniture do not count.

Walls most likely stop the line, as they do for the activation. Each frame:

- strafe term = the player's speed × the strafe input / `fMagnetismStrafeBaseSpeed`;
- target term, only for a moving actor: the angle between the target's direction of travel and the
  player's heading, folded into −90° to 90°, × the target's speed / the same base speed × −2/π;
- f = 1 − distance / `fMagnetismStrafeMaxDistance`. While f is above 0, the heading changes by
  (target term − strafe term) × the strafe-heading factor × the frame time × f;
- the look input works against the stick, so the view slows on the target. This is certain for up
  and down, and most likely for left and right. It is scaled by the turning speed in radians per
  second / π and by the frame time. Its horizontal part turns the heading, times the heading factor.
  Its vertical part turns the pitch, times the look factor.

The values are INI settings of the section `Combat`:

| Setting | Value |
| --- | --- |
| `fMagnetismStrafeMaxDistance` | 750 |
| `fMagnetismStrafeBaseSpeed` | 350 |
| `fMagnetismStrafeHeadingMult`, `fMagnetismObjStrafeHeadingMult` | 0.5 for an actor, 0 for an object |
| `fMagnetismHeadingMult`, `fMagnetismObjHeadingMult` | 1 for an actor, 0.5 for an object |
| `fMagnetismLookingMult`, `fMagnetismObjLookingMult` | 10 for an actor, 0.5 for an object |

At 180 units f is still 0.76, so the far part of the curve is hardly used. For an object the strafe
factor of 0 means no turn at all while the player walks past, and the factor of 0.5 only slows the
turn of the stick a little. In practice this is hard to see.

The rule stops while the target is gone or dead, all inputs are zero, the target is the
player's own mount, or the weapon is sheathed and the target is an actor.

## NPC attack tracking

When an NPC's combat logic starts a melee attack, the NPC keeps facing its target until the attack
ends.

- The tracking reaches up to the attack's reach + 512 units + both radii. A bash uses the bash
  reach, 141 units.
- The tracker runs at priority 3, and at priority 5 within the reach + 128 units + both radii.
- The aim is refreshed every 0.25 seconds. It is refreshed every 0.1 seconds only at priority 5
  against the player.
- Every combat turn asks for 2.25 on the [normalised
  scale](../formats/movement-types.md#normalized-speed). That is 1.25 times the running turn speed
  of the present movement type, with the angular acceleration doubled. It is the same in an attack,
  an approach, and a hold. Only an actor without a movement type turns at 2π radians a second.
- The turn stops inside the race's angle tolerance, at least 1 degree. During an attack that drives
  the body, the animation most likely decides the turn.
- No graph variable gives a turn rate. An attack reads the weapon speeds of the two hands,
  `weaponSpeedMult` and `leftWeaponSpeedMult`. They change the predicted time of the strike and do
  not turn the actor. No point in the attack where the tracking stops was found.
- The NPC does not slide toward the target.

## Projectile auto-aim

Every projectile the player fires turns a little toward one chosen target. No check for a gamepad
was found, so this most likely applies to the mouse too. An NPC's shots never turn this way.

### Picking the target

The game picks one target each frame. It needs the player to have 3D, a drawn weapon, and no state
that blocks it. A candidate is an actor in the high process level that:

- is not dead, has 3D, and is not the player's mount;
- is within 1800 units;
- has the centre and the top of its bounds both inside a screen window around the crosshair. The
  window's half-width is 6 × 0.005 of the screen;
- is in the player's view cone with a clear line of sight;
- is hostile to the player, or is a teammate of the player. It does not need to be in combat.

From the candidates, the game takes the one closest to the crosshair, by the sum of its screen
offsets. A game option takes the nearest one instead, but it is off. Nothing keeps a target: it is
picked again every frame, so it drops as soon as one of the rules fails. The pick is read at the
launch and not kept from the press of the button. The crosshair does not change. The HUD is told
when the target changes, most likely for the name and the health bar of the enemy.

### Turning the projectile

When the projectile is launched, its direction turns toward the centre of the target's bounding
sphere. When nothing is picked, or the crosshair ray hits the picked target itself, it turns toward
the point the ray hits. The largest turn is the same in both cases:

| Case | Largest turn |
| --- | --- |
| Third-person camera | `fAutoAimMaxDegrees3rdPerson`, 2° |
| First-person camera | `fAutoAimMaxDegrees`, 1° |
| Kill camera | Up to 15° |

This holds for an arrow, a bolt, and everything that carries a spell: aimed spells, dual casts,
beams and flames, shouts, scrolls, and staffs. A lobbed projectile turns only in the kill camera. On
a flying mount with a [locked target](#flying-mount-lock), the shot goes to the locked target
instead. A limit of 90° also exists, but it is the player's melee hit cone, with a melee weapon or
bare hands.

Example: in first person, an arrow aimed 3° to the left of a deer in the window leaves 2° to the
left of it.

```mermaid
flowchart TD
    F[Player fires a projectile] --> T{Auto-aim target<br/>picked this frame?}
    T -- no --> S[Aim at the point under the crosshair]
    T -- yes --> K[Aim at the centre of the target]
    S --> C{Third person?}
    K --> C
    C -- yes --> A2[At most 2°]
    C -- no --> A1[At most 1°]
```

## Flying-mount lock

While the player rides a mount whose race flies, as on a dragon, the Jump button locks a target.
By default each press flips the lock. With the INI setting `bTargetLockIsToggle` (section
`Gameplay`, default 1) off, the lock holds while the button is held.

- Candidates are actors only, within `fTargetLockXYRange` (section `Gameplay`, 7500 units) on
  the ground plane. The range is centred on the mount's combat target when it has one, else on
  the player. The mount is left out.
- The first candidate is locked. With no candidate there is no lock, and a notification says so.
- No way to lock an object was found.
- While locked, Sneak orders the mount to attack the target, and spells and shouts aim at it.
- The target is dropped when it is gone, dead, the mount, the player, not in an attached cell,
  or without AI process data. The lock then moves to the next stored candidate, and wraps
  around the list. With none left the lock is off. No range, line-of-sight, or time test ends it.
- The lock does not steer the player or the mount. The magnetism rule above does not run while
  riding.
