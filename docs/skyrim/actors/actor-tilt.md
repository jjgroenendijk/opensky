---
type: Game Behaviour
title: Actor tilt and angles
description: "How the game tilts an actor with the ground: which races tilt, the stored angles, how the tilt is drawn, the ground normal and probe rays, the update timer, and resets."
tags: [engine, actors, movement, collision, game-behaviour]
---

# Actor tilt and angles

An actor is drawn upright and turned only by its heading. A race with a tilt flag also leans
the body with the ground: a pitch (front and back) and a roll (left and right). This page
describes how the game finds the lean, how it draws it, and when it changes.

The tilt flags are `RACE` `DATA` flag `0x8` (Tilt Front/Back) and `0x10` (Tilt Left/Right)
([race data](../formats/race-data.md)). Lengths are game units.

## Which races tilt

No vanilla humanoid race has either flag. So a person is never drawn leaning, except during a
paired animation or by foot placement (below).

| Flags | Vanilla races |
| --- | --- |
| Front/back only | Horses (`HorseRace`, `CartHorseRace`), bears, wolves, dogs, deer, elk, sabre cats, goats, cows, skeevers, hares, chickens, foxes, horkers, boars, the riekling mount, `DLC2FakeCoffinRace` |
| Front/back and left/right | Spiders, chaurus, mudcrabs, the mammoth, the ash hopper, the elytra |

## The stored angles of an actor

A placed reference has three angles, X, Y, and Z, in its `DATA`
([placed references](../formats/placed-references.md)). For an actor (`ACHR`) the game uses them
in this way:

- Z is the heading.
- X is the look pitch. Movement turns it and clamps it to plus or minus 90 degrees, or to the
  sitting and mounted limits. It also turns the swim and fly direction.
- Y is not drawn.
- The ground tilt is a separate value. It is not X or Y, and `GetAngleX` and `GetAngleY` do not
  return it.

The game never draws X and Y on an actor's body. An `ACHR` placed with a non-zero X or Y, or an
actor after `SetAngle(x, y, z)`, is drawn upright. `SetAngle`, `MoveTo`, and `SetPosition` on an
NPC set Z, set X to 0, and leave Y as it was. On the player, `MoveTo` sets both X and Y to 0.

There are two exceptions:

- A flying actor, such as a dragon in flight, copies its stored X and Y into its tilt. It is
  drawn pitched and banked by them.
- When an actor starts to die, its stored angles become X = its tilt pitch, Y = 0, and Z = its
  heading.

## How the tilt is drawn

Every frame the game sets the rotation of the actor's 3D root in the third-person model to

```text
R = Rz(heading) · Rx(tilt pitch) · Ry(tilt roll)
```

The heading is the outer turn. The pitch then turns the body about its own right axis, and the
roll about its own forward axis. This is not the order of a reference's rotation, which turns X
first ([placed references](../formats/placed-references.md#rotation)).

- The pivot is the root's origin, the reference position: the feet. For a horse that is the
  ground point under the middle of the body. So with a nose-up pitch, the back of the body goes
  lower and the front goes higher.
- A negative pitch raises the nose. A positive roll raises the right side.
- A long body, a tilting race, and a body during an animation tilt (below) also turn their
  collision shape by the same rotation about the same point.
- The player's first-person root gets the heading only.

Example: a horse with heading 90 degrees (east) and pitch -0.3 rad has its nose 17 degrees up,
towards the east. The pitch turns the horse about the north-south axis here, not about the world X
axis.

## The ground normal for an upright body

An upright body (not a long body) uses the support normal of its character controller: the
normalised sum of the normals of all contacts that hold it up.

- Contacts on fixed, moving, and dynamic bodies all count.
- A contact with another character is made horizontal first. So another character never
  holds the body up and never tilts it.
- A step edge or a stair contact (steeper than 47 degrees, but taken by the step rule
  ([steps](../physics/ground-and-water-contact.md#steps))) is replaced by the normalised (nx, ny,
  1). That is 45 degrees for an upright face and less for a face that leans, so a stair leans the
  body towards the slope of the stair.
- With no support, in the air, the normal is zero, so both targets are 0 and the body eases
  back to level.
- Water is not a contact.

The targets come from the normal n and the actor's own forward axis f and right axis r, after
the heading:

```text
pitch target = n · f
roll  target = -(n · r)
```

Each target is used directly as radians, with no arcsine, and clamped to plus or minus 0.8203
(47 degrees). On walkable ground it is at most sin 47° = 0.731 rad (41.9 degrees). Example: on a
30-degree slope that rises ahead, n · f = -0.5, so the pitch target is -0.5 rad (28.6 degrees,
nose up).

## The ground height for a long body

A long body, such as a horse ([character shapes](../physics/character-shapes.md#long-bodies)),
measures ground heights at four probe points instead of using a normal.

- The probes are at plus and minus (half the body length - end radius) along the body's forward
  axis, and the same along its right axis. For a horse that is 63.47 units: the centres of the
  end spheres. The probes turn and tilt with the body.
- A contact that passed the step rule (a step edge or a stair) sets the height of the nearer
  front or back probe and of the nearer left or right probe. Two such contacts in one update are
  averaged.
- Ordinary walkable contacts set no height. So on smooth ground every probe uses a ray.
- The ray starts at the probe plus the 31-unit step height and goes 175 units straight down. It
  uses the actor's own collision filter. On a hit the height is the hit point; on a miss it is
  the end of the ray.

```text
span         = body length - 2 × end radius         (126.9 for a horse)
pitch target = atan((back height - front height) / span)
roll  target = atan((right height - left height) / span)
```

Each target is clamped to plus or minus 47 degrees, and only an axis whose flag is set is used.
Example: a horse whose front probe is 20 units higher than its back probe has a pitch target of
atan(-20 / 126.9) = -0.156 rad, 8.9 degrees nose up. A horse whose left probe is 20 units
higher than its right probe has a roll target of atan(-20 / 126.9) = -0.156 rad: the right side
goes down, so the body follows the ground. In the air the rays still look 175 units down.

## Other sources of the target

- After a teleport, and for a far actor (below), the normal is the navmesh triangle under the
  actor, and the upright-body formula is used.
- When the behaviour graph's foot placement reports a ground-align rotation, its foot rays hit
  ground, and the body is on the ground, that rotation sets the pitch and roll for the frame.
  This path does not check the race flags.

## When the tilt updates

```mermaid
stateDiagram-v2
    [*] --> Updating: moves, turns, teleports, or gets up
    Updating --> Updating: moves or turns again (timer back to 5 s)
    Updating --> Held: 5 s with no move and no turn
    Held --> Updating: moves, turns, teleports, or gets up
```

- The timer is set to 5 seconds when the actor wants to move (a wanted speed above 0.05 on any
  axis), has any velocity, or turns (a component of its forward vector changes by more than
  0.001). A teleport, a far-mode navmesh update, and the start of a get-up also set it.
- The timer counts down by the frame time. The tilt updates only while it runs, and only when
  the race has a tilt flag or the tilt is not zero.
- When the timer runs out, the tilt is held as it is. It does not ease back to level.
- Each update moves the tilt min(1, 10 × frame time) of the way to a target worked out fresh.
  At 60 frames a second that is 1/6 of the way. So the ground tilt cannot build up.

Who runs the update:

- A walking or standing actor with a character controller and 3D.
- A ridden horse and a horse that tows a cart run the normal update.
- Seated and mounted actors (riders, cart passengers, people on furniture) get a short
  controller update with no tilt update. Their tilt stays as it was, normally 0.
- Far mode runs only for an actor at the highest AI process level, once each frame in its
  movement update. It needs navmesh movement (the default), the actor on the ground and not
  driven by its animation, and a squared distance to the camera above 4096² when the actor is
  visible, or above 2048² when it is not. It never runs for the player, a seated or mounted
  actor, or the horse the player rides. With n the navmesh normal, the pitch target is
  n · forward and the roll target is −(n · right), each clamped to plus or minus 47 degrees,
  for flagged axes only. Each frame the tilt moves 30% of the way: value += (target − value) ×
  0.3. The step is not scaled by the frame time.
- An actor without 3D or without a controller has no tilt.

## When the tilt is reset

| Event | Effect |
| --- | --- |
| `MoveTo`, `SetPosition`, or `SetAngle` on an NPC | A tilting race takes the navmesh target at once; the timer starts |
| Start of a get-up after a ragdoll | Pitch and roll become 0 |
| Resurrect | Pitch and roll become 0 |
| End of a paired animation | Each axis whose race flag is off becomes 0 |
| `DisableCharacterPitch` from the graph | The front/back flag is off and the pitch becomes 0; the roll is left alone |
| `EnableCharacterPitch` from the graph | The front/back flag is on, even for a race without it |
| Loading a dead or knocked-down actor with saved ragdoll data | Pitch and roll become 0 |

Only the werewolf and vampire lord graphs send the two pitch events. No horse, dragon, or other
creature graph does, and no graph variable, jump, ragdoll, or attack switches the pitch. The
kill-move states whose names contain `DisablePitch` send no pitch event.

The tilt pitch, the tilt roll, the blend rate, and the controller flags are saved with the
actor's movement data and restored on load. So a load keeps the tilt.

During a paired or synchronised animation, the clip's root rotation for the frame is split into
angles. The X part is added to the pitch and the Y part to the roll, with no clamp, and the Z
part goes to the heading. This is the only way the tilt builds up, and it ends with
the animation.

## Riders and passengers

- The player on a mount: the third-person body uses the mount's pitch and roll.
- An NPC rider uses its own held tilt, normally 0, not the horse's.
- A seated cart passenger is drawn with the cart body's whole transform, the cart's pitch and
  roll included. Only its position and heading are written back to the passenger's reference.
- `ExitCartBegin` ends that link. From the next frame the passenger is drawn with its heading
  and its own tilt, normally 0, so the cart's tilt is gone. `ExitCartEnd` and `ExitCartBegin`
  leave the stored angles alone: X is the look pitch, Y is unchanged, Z is the cart's last
  heading ([vehicles](../world/vehicles.md#leaving-a-vehicle)).

`TetherToHorse` gives the horse the cart's three stored angles, but the horse is drawn with its
heading and its own tilt only. After that the cart never changes the horse's angles or tilt
([cart tow rig](../world/cart-tow-rig.md)).
