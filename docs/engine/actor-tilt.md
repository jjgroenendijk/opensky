---
type: Subsystem
title: Actor tilt and angles
description: How the game leans an actor's body to the ground, how it draws an actor's
  rotation, and which of an actor's stored angles it ignores.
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
NPC set Z, set X to 0, and leave Y as it was.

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
towards the east. In OpenSky's terms the pitch turns the horse about the north-south axis here,
not about the world X axis.

## The ground normal for an upright body

An upright body (not a long body) uses the support normal of its character controller: the
normalised sum of the normals of all contacts that hold it up.

- Contacts on fixed, moving, and dynamic bodies all count.
- A contact with another character is made horizontal first. So another character never
  holds the body up and never tilts it.
- A step edge or a stair contact (steeper than 47 degrees, but taken by the step rule
  ([steps](ground-and-water-contact.md#steps))) is replaced by the normalised (nx, ny, 1). That
  is about 45 degrees, so a stair leans the body towards the slope of the stair.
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

A long body, such as a horse ([character shapes](character-shapes.md#long-bodies)), measures
ground heights at four probe points instead of using a normal.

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
roll  target = atan((left height - right height) / span)
```

Each target is clamped to plus or minus 47 degrees, and only an axis whose flag is set is used.
Example: a horse whose front probe is 20 units higher than its back probe has a pitch target of
atan(-20 / 126.9) = -0.156 rad, 8.9 degrees nose up. In the air the rays still look 175 units
down.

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
- A far NPC on the ground, not seated, with navmesh movement on (the default), snaps to the
  navmesh when it is more than 4096 units away and visible, or 2048 units away and not visible.
  Its tilt then moves 30% of the way to the navmesh target at each update, for flagged axes
  only. A horse the player controls is left out.
- An actor without 3D or without a controller has no tilt.

## When the tilt is reset

| Event | Effect |
| --- | --- |
| `MoveTo`, `SetPosition`, or `SetAngle` on an NPC | A tilting race takes the navmesh target at once; the timer starts |
| Start of a get-up after a ragdoll | Pitch and roll become 0 |
| Resurrect | Pitch and roll become 0 |
| End of a paired animation | Each axis whose race flag is off becomes 0 |
| The animation event that turns character pitch off | The front/back flag is off and the pitch becomes 0 until the event that turns it on |
| Loading a dead or knocked-down actor with saved ragdoll data | Pitch and roll become 0 |

The tilt pitch, the tilt roll, the blend rate, and the controller flags are saved with the
actor's movement data and restored on load. So a load keeps the tilt.

During a paired or synchronised animation, the animation's X and Y turns are added to the pitch
and roll each frame, with no clamp. This is the only way the tilt builds up, and it ends with
the animation.

## Riders and passengers

- The player on a mount: the third-person body uses the mount's pitch and roll.
- An NPC rider uses its own held tilt, normally 0, not the horse's.
- A seated cart passenger is drawn with the cart body's whole transform, the cart's pitch and
  roll included. Only its position and heading are written back to the passenger's reference.
- `ExitCartBegin` ends that link. From the next frame the passenger is drawn with its heading
  and its own tilt, normally 0, so the cart's tilt is gone. `ExitCartEnd` and `ExitCartBegin`
  leave the stored angles alone: X is the look pitch, Y is unchanged, Z is the cart's last
  heading ([vehicles](vehicles.md#leaving-a-vehicle)).

`TetherToHorse` gives the horse the cart's three stored angles, but the horse is drawn with its
heading and its own tilt only. After that the cart never changes the horse's angles or tilt
([cart tow rig](cart-tow-rig.md)).

## Where OpenSky differs

OpenSky stores an actor's tilt pitch and roll in its X and Y angles and draws them in the game's
order: heading first, then pitch about the actor's own right axis, then roll. The placed X and
Y of an `ACHR` are not drawn. The blend, the 5-second hold, the long-body probe rays, the resets
on `SetAngle`, `SetPosition`, `MoveTo`, and resurrect, and the riders and passengers follow the
rules above. `openskycli game state packages <ref>` shows the `angles`, and
`openskycli game debug angle` turns a reference as `SetAngle` does.

[WARNING] A probe ray sees terrain and static collision only. A character or a loose body under
a probe is not seen.

[WARNING] OpenSky has no navmesh target. A script move or a resurrect sets the tilt to 0, and a
walk then works the tilt out from the ground. A far actor uses the same rules as a near one.

[WARNING] OpenSky does not reset the tilt at a get-up, at the end of a paired animation, on the
event that turns character pitch off, or on loading an actor with ragdoll data. A paired
animation does not add its turns to the tilt.

[WARNING] OpenSky keeps no look pitch for an NPC, so `state packages` shows none.
