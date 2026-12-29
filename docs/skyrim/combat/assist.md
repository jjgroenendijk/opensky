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
  and the reach of telekinesis. The weapon must be drawn. The line is thick: a ball of 16 units
  radius moves along it, so a near miss of up to 16 units counts. It must touch a solid body part.
  With several actors on the line, the last one before a wall counts. An actor that is the present
  activation target counts too, and takes the place of the one on the line.
- **An object** is only the present activation target, so it is at most 180 units away. No drawn
  weapon is needed. Containers, doors, trees, plants, and furniture do not count.

Statics, terrain, and the ground stop the line. In first person it starts at the camera. In third
person it starts at the first-person camera point, moved by the sideways and up offset of the
third-person camera, and not at the camera behind the player.

Each frame, with a turn to the right positive:

- strafe term = the player's speed × the strafe input / `fMagnetismStrafeBaseSpeed`, with a strafe
  to the right positive;
- target term, only for a moving actor: the target's speed / the same base speed × the angle of its
  walk against the player's heading / 90°. The angle is folded: 90° to the right gives 1, 45° and
  135° to the right give 0.5, and 90° to the left gives −1. A target that walks straight away or
  straight toward the player gives 0;
- f = 1 − distance / `fMagnetismStrafeMaxDistance`. While f is above 0, the heading changes by
  (target term − strafe term) × the strafe-heading factor × the frame time × f. The distance is
  measured in three dimensions between the feet of the player and of the target;
- the look term works against the stick, so the view slows on the target. It reads the finished
  [look value](../camera/player-camera.md#right-stick), after the sensitivity. It multiplies this
  value by the turning speed in radians per second / π and by the frame time. Its x part, times the
  heading factor, turns the heading. Its y part, times the look factor, is added to look y before the
  × 0.1 of the pitch change. It does not use f. The turning speed is the larger of the two
  rotate-in-place speeds, walk and run, of the player's present
  [movement type](../formats/movement-types.md). Without a movement type it is
  `fActorDefaultTurningSpeed`, 2π. The term is skipped when look input × turning speed / π is 0.0001
  or less.

So both the strafe term and the target term turn the player toward the target. A strafe to the right
turns the view to the left, and a target that walks to the left does the same.

The values are INI settings of the section `Combat`. `Skyrim_Default.ini` in the install sets two of
them, and those values apply in play:

| Setting | Program default | `Skyrim_Default.ini` |
| --- | --- | --- |
| `fMagnetismStrafeMaxDistance` | 750 | - |
| `fMagnetismStrafeBaseSpeed` | 350 | - |
| `fMagnetismStrafeHeadingMult` (actor) | 0.5 | 0 |
| `fMagnetismObjStrafeHeadingMult` (object) | 0 | - |
| `fMagnetismHeadingMult` (actor) | 1 | - |
| `fMagnetismObjHeadingMult` (object) | 0.5 | - |
| `fMagnetismLookingMult` (actor) | 10 | 0 |
| `fMagnetismObjLookingMult` (object) | 0.5 | - |

The strafe-heading factor scales the strafe term and the target term. So in a stock game neither term
turns the player, for an actor or for an object. What is left is the look term. It takes away a
fixed share of the turn:

| Direction | Share taken away | Actor | Object |
| --- | --- | --- | --- |
| Left and right | heading factor / π × (turning speed / rotate-in-place run speed) | 31.8% | 15.9% |
| Up and down | look factor × turning speed / π × frame time | 0 | 0.83% at 60 frames a second |

The left and right share does not change with the frame rate, the sensitivity, or the distance. No
movement type has a walk value above its run value, so the turning speed is the run speed. With a
full stick and `NPC_Default_MT`, the view first turns at 121° a second, at 82° on an actor, and at
102° on an object. After 0.92 s this is 302°, 206°, and 254°.

No rule limits the look term, so with other values it could turn the view against the stick. The
stock values cannot do this.

Example with the program's own factor of 0.5: a target 100 units away walks to the left at 175 units
a second, and the player stands still. The turn is 0.5 × 0.5 × (1 − 100/750) = 0.217 radians a
second to the left, about 12°.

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

The game picks one target each frame. It needs the player to have 3D and no state
that blocks it. A candidate is an actor in the high process level that:

- is not dead, has 3D, and is not the player's mount;
- is within 1800 units;
- has a [box on the screen](#the-box-on-the-screen) that overlaps a small window around the
  crosshair, in both directions. The window reaches 0.03 to each side, on a scale where the centre
  is 0 and the screen edge is 1. That is 3 % of half the screen;
- is seen by the player's character ([below](#the-line-of-sight));
- is hostile to the player, or is a teammate of the player. It does not need to be in combat.

The game walks through the list of candidates. Each has two offsets, sideways and up and down: the
absolute distance from the screen centre to the middle of its box. A candidate takes the place of the
best one so far when one of the two is smaller, and then both of its numbers count. The first
candidate is compared with 0.5 in both directions. Example: A has the offsets 0.01 and 0.10, and B
has 0.04 and 0.05. The later one in the list wins, whichever it is.

The list holds the actors with full AI processing. A new actor goes to the end. When an actor leaves,
the last one takes its place. A game option takes the nearest candidate instead, but it is
off. Nothing keeps a target: it is
picked again every frame, so it drops as soon as one of the rules fails. The pick is read at the
launch and not kept from the press of the button. The crosshair does not change. The HUD is told
when the target changes, most likely for the name and the health bar of the enemy.

The pick and the crosshair ray run while the weapon or spell is drawn, and also with sheathed hands
while the player has a teammate. Otherwise they stop, and the last values stay.

### The box on the screen

The box has the centre of the bounding sphere of the actor's loaded model as its middle. From there,
two half-sizes go along the camera's own axes, before the projection to the screen:

- to the left and to the right, the maximum X of the actor's bounds box, about half the width of the
  body. Without a loaded box it is the one of the base record's `OBND`. The actor's scale is not
  applied;
- up and down, the full radius of the bounding sphere.

The edges are cut off at the edges of the screen. An actor whose box fills the whole width or the
whole height of the screen is no candidate. So a very near actor is left out: one nearer than the
sphere's radius / tan(half the vertical field of view), when the crosshair is on its centre. Example
with round numbers: a radius of 64 units and a tangent of 0.4 give 160 units. An actor behind the
camera is left out too.

### The line of sight

The test comes from the player's own [detection](../ai/detection.md) of the actor. It does not use
the camera, also in third person.

- The line starts at the eyes of the player's character. It ends at a point of the candidate: at 0.5,
  then 0.85, then 0.15 of its eye height. One clear line is enough, and a line that hits the
  candidate itself is clear.
- The candidate must be less than 95° to either side of the character's heading. The angle is flat,
  so height does not matter. The screen window is much stricter in practice.
- The game asks for a new answer after 0.25 s. An answer older than 1 s fails the candidate until the
  new one is there.

### Turning the projectile

The launch direction is worked out in this order:

1. Take the character's own heading and pitch.
2. Raise the pitch by the [tilt angle](projectiles.md#range-settings). This gives the tilted line.
3. When there is an aim point, work out the heading and the pitch from the launch point to it.
4. Take the difference to the tilted line. The sideways part and the up and down part are each
   limited to the largest turn, apart from each other.
5. The launch direction is the tilted line plus the limited difference. Without an aim point an arrow
   or a bolt leaves on the tilted line, and a spell, shout, scroll, or staff on the aim line.

So the turn can take the tilt away again. The aim point is:

| Case | First person | Third person |
| --- | --- | --- |
| A target is picked | The centre of its bounding sphere | The same |
| A target is picked, a bow, crossbow, or staff is in the right hand, and the crosshair ray hits the target itself | None | The point the ray hits |
| Nothing is picked | None | The point the ray hits |

The second row looks only at the weapon in the right hand. It holds for every shot of the player, also
for a shout and for a spell from the left hand beside a staff. The target must be the first thing the
ray hits. The point is on its collision shape.

The crosshair ray is `fAutoAimMaxDistance` (1800) units long and starts at the camera, along its
view. While the player turns the camera freely around the character, it starts at the character's
launch node, or at body height without one, and follows the character's heading and pitch. When it
hits nothing, its far end is the aim point. It never hits the player.

- Statics, moving statics, terrain, the ground, trees, clutter, props, and actor bodies stop it.
- Water, triggers, see-through objects, loose weapons, spell bodies, and traps do not.
- While a target is picked, the movement shapes of other actors let the ray pass.

The largest turn:

| Case | Largest turn |
| --- | --- |
| Third-person camera | `fAutoAimMaxDegrees3rdPerson`, 2° |
| First-person camera | `fAutoAimMaxDegrees`, 1° |
| Kill camera | Up to 15° |

In the kill camera the wanted pitch makes up for gravity, when the projectile has gravity. A weapon
that fires several projectiles adds its spread after the turn.

Some kinds have their own rules:

| Kind | No aim point | With an aim point |
| --- | --- | --- |
| Arrow, bolt | The tilted line | The turn above |
| Aimed spell, shout, scroll, staff | The aim line, with no tilt | The turn above, counted from the line that is tilted by the arrow's angle |
| Beam | The aim line | The turned direction for its first hit test. After that the beam follows the aim line |
| Flame | The aim line | The aim line. A flame does not turn |
| Lobbed | The aim line | The aim line |

Touch, target actor, target location, and held rays without a projectile have no turn. A target actor
spell uses [the actor at the crosshair](../magic/spell-delivery.md#target-actor).

In the kill camera, beams, flames, and lobbed projectiles do turn toward the target. On
a flying mount with a [locked target](#flying-mount-lock), the shot goes to the locked target
instead. A limit of 90° also exists, but it is the player's melee hit cone, with a melee weapon or
bare hands.

| Example, with the target or wall point level with the launch point | Tilted line | Launch direction |
| --- | --- | --- |
| First person, arrow at a wall, nothing picked | 2° up | 2° up |
| First person, bolt at a wall, nothing picked | 1° up | 1° up |
| First person, arrow, a picked target 3° to the right | 2° up | 1° to the right, 1° up |
| First person, arrow, a picked target 0.6° to the right and 1.5° up | 2° up | 0.6° to the right, 1.5° up |
| First person, firebolt, a picked target straight ahead | 2° up | 1° up |
| Third person, arrow at a wall, nothing picked | 2.5° up | 0.5° up |
| Third person, arrow, a picked target 3° to the right | 2.5° up | 2° to the right, 0.5° up |

```mermaid
flowchart TD
    F[Player fires a projectile] --> T{Auto-aim target<br/>picked this frame?}
    T -- no --> V{Third person?}
    T -- yes --> H{Bow, crossbow, or staff in the<br/>right hand, and the crosshair ray<br/>hits the target itself?}
    H -- yes --> V
    H -- no --> K[Aim at the centre of the target]
    V -- no --> N[No turn]
    V -- yes --> S[Aim at the point the ray hits,<br/>at most 2° on each axis]
    K --> C{Third person?}
    C -- yes --> A2[At most 2° on each axis]
    C -- no --> A1[At most 1° on each axis]
```

### Where the shot starts

A shot starts at a node of the skeleton that is drawn at that moment, the first-person arms or the
body. It never starts at the camera.

| Shot | Node |
| --- | --- |
| Arrow | `WEAPON`, the hand that holds the nocked arrow |
| Bolt | `NPC R MagicNode [RMag]` |
| Spell from a hand, staff, scroll | `NPC L MagicNode [LMag]` or `NPC R MagicNode [RMag]`. A dual cast uses the left one |
| Shout | `NPC Head MagicNode [Hmag]` of the visible skeleton |

Without the node, a weapon's shot starts 96 units above the shooter's position, and a spell at 70 %
of the height of the shooter's bounds.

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
