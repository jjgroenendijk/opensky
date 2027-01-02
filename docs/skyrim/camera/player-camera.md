---
type: Game Behaviour
title: Player camera
description: The first-person and third-person camera modes, the third-person pivot, the Toggle POV key and the mouse wheel, the look pitch limits, and how the mouse and the stick turn the view.
tags: [engine, camera, player, rendering, locomotion]
---

# Player camera

## Camera modes

The game's first-person eye is the `Camera1st [Cam1]` node of the first-person skeleton, not a
capsule eye height ([first person](first-person.md#anchoring-the-rig)).

### The third-person pivot

The third-person camera looks at the player from a pivot, a point above the feet. Nothing here
follows the player's [scale](../actors/actor-resolution.md#the-player), so a tall player looks
taller in the picture.

- The pivot height is the height of the node `Camera3rd [Cam3]` inside the third-person skeleton,
  before scale, read in each frame. It is added to the world place of the model's root.
- The meshes give 121.0 for the human male, human female, and Vampire Lord skeletons, and 132.04 for
  the werewolf. A clip can move the node: it is at 48.75 while the player sits on a dragon.
- A skeleton without the node gives a height of 0. While the model is not loaded, the reference's
  place is used.
- On a dragon the target is still the player. So the pivot follows the climb on and off, and in the
  air it follows the dragon's saddle.
- On a horse the target is the horse. The pivot is the root of the horse's model plus 120.5 times
  the horse's scale, straight up, also on a slope. 120.5 is the rest height of `Camera1st [Cam1]` in
  the first-person skeleton (118 until that is loaded). No pose of the horse or its rider changes
  it.
- The pivot itself never glides. Only the offset, the zoom, and [the way back from a
  wall](#the-way-back-from-a-wall) do.
- The shoulder offset is a fixed number of units, turned with the camera:

| Camera | Weapon away: right, forward, up | Weapon drawn: right, forward, up |
| --- | --- | --- |
| On foot | 30, 0, -10 | 0, -100, 20 |
| Horse | the [race's camera offset](../world/riding.md#the-camera-on-a-horse), or 0, -300, 0 without one | 0, -150, 90 |
| Flying mount | 0, -600, 0 | 0, -150, 90 |

- The distance follows [the zoom](#the-distance), and the forward part of the offset is added to it.

The offset follows the weapon being drawn or put away. Combat, sneaking, sprinting, the kind of
weapon, and aiming do not change it.

- The animation event `BeginWeaponDraw` or `weaponDraw` starts the change to the drawn offset. So
  the camera moves early in the draw. One-handed weapons, bows, staffs, bare hands, and a spell in
  the right hand send these events.
- The animation event `weaponSheathe` starts the change back. The earlier `BeginWeaponSheathe` does
  not.
- The start of the werewolf effect and of the Vampire Lord effect, and `Game.SetBeastForm(false)`,
  also set the offset for a weapon that is away. So does a fast travel that ends a ride, and going
  to jail while riding.
- A rider's right hand can change from a weapon to nothing, a staff, a spell, or a torch. The game
  then puts the weapon away and sets the offset for a weapon that is away at once, without the
  sheathe event. The change is still a glide. The weapons are swords, daggers, war axes, maces,
  greatswords, battleaxes, warhammers, bows, and crossbows. Only the right hand counts, and a
  change from no weapon to a weapon sets nothing.
- The offset on foot changes together with the mount's, so it is right after the dismount. A ride
  starts at the offset for a weapon that is away, with no glide.
- The change is a glide. In each frame each axis moves by 3 times the frame time of the way that is
  left, or the whole way when that share is above 1. About 5% is left after one second.
- Entering third person from first person starts at the target offset, with no glide.
- A new game starts with the offset 0, 0, 0. It stays there until the first change.

Example: a High Elf man of height 1.08 and a Breton woman of height 0.95 both have the pivot at 121.
On a horse of scale 1, at zoom 0 with a level look, the camera is 300 + 155 = 455 units behind the
root of the horse and 120.5 above it.

- The first draw event comes at the start of the clip on a horse too. These are the times of the two
  other events in the mounted clips, in seconds:

| Mounted clip | `weaponDraw` | `weaponSheathe` |
| --- | --- | --- |
| One-handed sword | 0.567 | 0.9 |
| Dagger | 0.6 | 0.9 |
| War axe, mace | 0.467 | 0.833 |
| Two-handed weapon | 0.6 | 0.803 |
| Bow | 0.467 | 0.533 |
| Crossbow | 0.533 | 0.533 |

### How the camera follows the heading

The third-person camera glides to the player's heading at 10 radians (573 degrees) a second, and is
never more than 30 degrees behind. It uses the heading of the frame before, so it is always one
frame late. This holds for every change of the heading: the controls, a script, and a [clip that
turns the player](../animation/clip-driven-movement.md). In the free turn there is no glide: the
camera's yaw is the heading plus the free yaw.

### The free turn

In third person a player who stands still can look at the character from all sides: the camera turns
and the character does not. The game tests this in each frame. All of these must hold:

- the view is the normal third-person view;
- the weapon is not out: it counts as out from `weaponDraw` to the sheathe event;
- the player's movement speed is exactly 0;
- the player is not shouting, and is not in plain bleedout.

During a clip that moves the player, the speed is the travel of the clip per second, and below 0.01
units a second it counts as 0. So the free turn also works in a clip that stands or turns on the
spot.

Look left and right adds `3 x look x frame time` radians to a free yaw, and look up and down adds
the same to a free pitch. A positive yaw turns the camera clockwise, to the right. The yaw has no
limit. The player's pitch plus the free pitch stays within 90 degrees up and down.

The free turn never glides back. When one of the conditions fails, all of this happens in one frame:

1. The player's heading gains the free yaw.
2. The player's pitch gains the free pitch.
3. Both free values become 0.

So the picture does not jump, and the character snaps to where the camera looks. A change to another
view sets both values to 0 and turns nobody.

The end of a ride on a horse or a dragon sets the free yaw to 0.32 and the free pitch to 0, also
when the rider [comes off at once](../world/riding.md#off-at-once). It does so only when the view
goes back to third person, and not after a cart.

Example: the player gets off a horse with the weapon away and stands. The camera looks 18.3 degrees
to the right of the character. It stays so until the player walks, draws, or shouts. Then the
character turns 18.3 degrees to the right at once.

### When an actor stands still

| Who asks | Standing still |
| --- | --- |
| The free turn, the yaw of the [horse camera](../world/riding.md#the-camera-on-a-horse), the held Toggle POV key | The speed is exactly 0 |
| The `GetMovementDirection` condition, sneaking, and detection | The speed is below 5 units a second |

It is the speed that the movement system orders in this frame, not the change of place. So an actor
that pushes against a wall still moves. While a clip moves the actor, it is the travel of the clip
in this frame, divided by the frame time. The player's controls turn a result of 5 or less into 0. A
rider counts with the speed of the mount.

### Toggle POV and the mouse wheel

The game's Toggle POV key tells a tap from a hold. `f1st3rdSwitchDelay` is 0.25 s and
`fTogglePOVDelay` is 0 s; no data file sets either. The third-person camera has a zoom from -0.2,
the closest, to 1, the farthest. The zoom glides toward its target at 0.8 a second.

A new game starts at zoom 0, a distance of 155 units. The zoom saved for a tap is 0 too, so the
first tap starts at -0.2 and glides out to 0. A save keeps the target zoom, the zoom saved for a
tap, the target of the shoulder offset, and the free turn of the camera around the player: its yaw,
its pitch, and whether it is on. A load puts the zoom and the shoulder offset at the stored values
at once, with no glide.

From first person, while a view switch is allowed:

- A tap, released before 0.25 s, goes to third person. The camera starts at the closest zoom and
  glides out to the zoom saved from the last time in third person.
- A hold of 0.25 s or more goes to third person at once, at the closest zoom. The release then
  does nothing.
- Zoom out on the wheel goes to third person and stays at the closest zoom.

From third person, while the key is held and the player's movement speed is exactly 0, the hold
mode runs: look up and down changes the zoom at once, with no glide, by 0.05 times the input of each
frame, within -0.2 to 1. Look left and right turns the camera around the player by 3 times the input
times the frame time. That turn is the same [free turn](#the-free-turn). On release both of its
values become 0 and the character does not turn, unless the free turn also runs without the key.
The game adds up the zoom change made during the hold. On release the view goes back to
first person when that change is exactly 0, or when an INI switch to return from the vanity view
is on (it is off by default) and the hold lasted more than 0.25 s. So a short tap with no zoom goes
to first person. The switch saves the current zoom, sets the target to -0.2, and becomes first
person when the zoom gets there, if the camera's target is the player.

Without the key, each wheel step in third person moves the target zoom by 0.075, within -0.2 to 1.
Zooming in at the closest zoom switches to first person at once, under the same conditions as
the release. The step, the glide, and the limits are the same on a mount.

The key and the switch are ignored when camera switching is off in the control map or a script
has turned the POV switch off (`DisablePlayerControls`), while the player is knocked down or a
ragdoll, and on a flying mount. In the horse and dragon camera states the release is swallowed, so
the view does not switch there; on a horse the camera's target is the horse, so the zoom-in switch
does not happen either. The horse and the dragon camera [keep a zoom of their
own](../world/riding.md#the-camera-on-a-horse). Neither the key nor the wheel checks for furniture
or carts.

### The distance

`near + zoom * (far - near)` gives the distance from the pivot:

| Zoom | On foot and on a horse | On a flying mount |
| --- | --- | --- |
| -0.2 | 66 | 960 |
| 0 | 155 | 1200 |
| 1 | 600 | 2400 |

The far distance of a flying mount is 4 times the one on foot. It holds for the whole ride, on the
ground too. A look below level adds `100 * degrees / 90`, on foot and on a mount. The pivot is above
the player.

Example: the player sits on a dragon with the weapon away and looks level, at zoom 0. The camera is
1200 + 600 = 1800 units behind. With the weapon drawn it is 1200 + 150 = 1350 behind and 90 up.

### The way back from a wall

A sphere of radius 15 [pushes the camera in front of walls](actor-camera-fade.md). Once nothing is
in the way, the camera goes from the last pushed place to its own place. The share of the way starts
at 0 and grows by 3 a second, so it takes 1/3 s. The way back ends at once when the squared distance
between the two places is 4000 or less, about 63 units.

## Pitch limits and the first-person spring

In the game the look pitch is held within 90 degrees up and down. While the player sits (sit state 1
to 4), the limit down is 40 degrees. A mounted player has other limits
([riding](../world/riding.md#steering)). On foot the first-person eye trails the body on a damped
spring, so a step does not jerk the view; [camera on a
vehicle](vehicle-camera.md#the-first-person-spring) gives its numbers.

## Look input

First and third person turn the view by the same rules. The mouse and the stick both give a look
value with an x and a y part.

- Yaw speed = look x × the "rotate in place, run" speed of the player's movement type. For
  `NPC_Default_MT` that is 180 degrees a second.
- Pitch change in each frame = look y × 0.1 radians.
- Look left and right does nothing while a clip drives the player without `bAllowRotation`, except
  in the free turn. Look up and down [still
  works](../animation/clip-driven-movement.md#look-input-during-such-a-clip).
- When the [field of view](field-of-view.md) is narrower than the default (80), as in a block or a
  bow zoom, the pitch change is also multiplied by current ÷ default field of view.

### Mouse

The sensitivity is 0.0125 by default and runs from 0.01 to 0.05.

| Axis | Turn in radians | At the default |
| --- | --- | --- |
| Yaw | counts × sensitivity × 0.0628 | 0.045 degrees a count |
| Pitch | counts × sensitivity × 0.085 | 0.0609 degrees a count |

Neither depends on the frame rate. The invert Y setting flips the pitch first.

### Right stick

Each part of the stick runs from −1 to 1. Each frame does these steps in order:

1. With invert Y on, y is flipped.
2. A timer counts while the stick is fully out: the square of its length is within 0.0001 of 1.
   Otherwise the timer is 0.
3. The stick snaps to the axes. For each axis, take the size of the other axis, at most 0.15. This
   axis comes nearer to 0 by that amount, but not past 0. Then it is divided by 1 − that amount.
4. With m the new length of the stick, both axes are multiplied by
   `0.115141 m − 0.382666 m² + 2.02865 m³ − 0.754499 m⁴`. The axes are not made unit length first.
   At full stick the factor is 1.0066.
5. Both axes are multiplied by a growth value. It goes in a straight line with the timer, from 1 to
   2.5 in 0.92 s. For another sensitivity, let r = default ÷ the player's sensitivity. The end value
   is then 2.5 r, at least 1, and the time is 0.92 r seconds.
6. Both are multiplied by the sensitivity: 0.66672 by default, and 0.4445 to 1.5556 in all.
7. y is multiplied by 0.5625.
8. y is multiplied by the frame time × 30. The frame time counts as at most 1/20 s.

At the default sensitivity:

| Full stick on one axis | At the start | After 0.92 s |
| --- | --- | --- |
| Yaw, degrees a second | 121 | 302 |
| Pitch, degrees a second | 65 | 162 |

These speeds hold without a target. On an actor or an object under the crosshair,
[melee magnetism](../combat/assist.md#melee-magnetism) slows the view.

Example: a half push on one axis has the factor 0.168, and the axis itself is 0.5. The product is
0.084, so the view turns at about a twelfth of the speed of a full push.
