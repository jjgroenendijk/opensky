---
type: Game Behaviour
title: Papyrus translation
description: The path, speed, and turning of TranslateTo and the spline moves, their events, what stops them, and how a save keeps a running move.
tags: [engine, papyrus, rendering]
---

# Papyrus translation

`TranslateTo` and the three `SplineTranslateTo` natives move an object over time. A speed is in
units per second and a rotation speed in degrees per second.

## The path

Both kinds of move use one curve, a cubic Hermite curve. It goes from the start S to the target E. A
tangent is the direction and strength with which the curve leaves S or reaches E. With the start
tangent A, the end tangent B, and the progress t from 0 to 1:

```text
position(t) = (2t^3 - 3t^2 + 1) S + (t^3 - 2t^2 + t) A + (3t^2 - 2t^3) E + (t^3 - t^2) B
```

| Move | A | B | Rotation mode |
| --- | --- | --- | --- |
| `TranslateTo`, `TranslateToRef` | 0 | 0 | 0 |
| The spline moves | The magnitude times the forward direction of the start rotation | The magnitude times the forward direction of the target rotation | 1 |

- Forward is the object's own +Y axis, with its pitch.
- With tangents of 0 the path is a straight line.
- **Height.** When the square of the flat distance from start to target is over 0.001, the height
  does not follow the curve. It goes in a straight line with the flat progress. Only a nearly
  vertical move uses the curve for its height.
- `SplineTranslateToRefNode` is the same move. It reads the world position and rotation of the node
  once, at the call. When the node moves later, the target stays.

## Speed

The speed is nearly constant along the path, so t does not grow evenly. Each update looks for the
next point on the curve at a straight distance of speed × frame time, within 10 %. A step is never
under 0.05 units. The move ends when less than one step is left.

Example: 100 units a second at 60 frames a second gives about 1.67 units a frame.

- A speed of 0 or below is no error: the object creeps on by 0.05 units a frame.
- With the target equal to the start, the move ends at the first update.

## Rotation

- **Mode 0.** The angle is the start angle plus the short way round times (3t² - 2t³). On a straight
  move this is the share of the distance that is done, so the object turns evenly.
- **Mode 1.** The object faces along the path with yaw and pitch, and with no roll. It turns to the
  target rotation only after it has arrived.
- Each axis takes its own short way, at most 180°.
- **The cap.** The most an axis turns in a frame is the maximum rotation speed times the frame time.
  A maximum of 0 means no cap. When one axis reaches the cap, all three axes are limited to it in
  that frame.
- A move never sets the angle of the player.

Example: a spline move with a maximum of 30° a second arrives while the object is still 60° off. The
object stands at the target and turns for 2 more seconds.

## Events

| Event | When |
| --- | --- |
| `OnTranslationAlmostComplete` | t passes 0.9. This is a share, not a time. On a straight move it is 97.2 % of the distance |
| `OnTranslationComplete` | The position has arrived, and the rest of the turn fits in the cap of one frame |
| `OnTranslationFailed` | The move cannot start, or `StopTranslation` stops a running move |

On a very short move the first two can come in the same update, "almost" first. Example: an object
moves 1,000 units at 100 units a second. "Almost" comes after about 9.7 s, and "complete" after 10
s.

`StopTranslation` sends nothing when no move runs. On an object with no parent cell the script log
says "Failed to stop moving reference because it has no parent cell".

## What other calls do to a running move

| Call | Result |
| --- | --- |
| A new move | Replaces the old one, from the present place |
| `SetPosition` | The next update puts the object back on the path |
| `SetAngle` | The object turns back, within the cap |
| `MoveTo` | Most likely it does not cancel the move, and the object jumps back to the old path |
| `Disable` | Most likely the move goes on unseen |
| `Delete`, `Reset`, death, grabbing | No step is known that cancels the move |

None of these is known to send a translation event. For a new move the Creation Kit wiki says
otherwise: `OnTranslationFailed` comes "when the object reference failed translating to the
destination for any reason (including when a new request is submitted)"
([OnTranslationFailed](https://ck.uesp.net/wiki/OnTranslationFailed_-_ObjectReference)). Which one
is right is not confirmed in the running game.

The calls have errors of their own in the script log: "cannot be moved", "cannot be rotated",
"Cannot move a None object", "Cannot reset a None object", "Cannot move the player because they are
dead", and "Cannot rotate the player because they are dead".

## No 3D, cells, and menus

- With no 3D or no parent cell at the call, `OnTranslationFailed` is sent, and the script log says
  "Failed to setup moving reference because it has no parent cell or no 3D". Any other failure logs
  "Failed to setup moving reference" and sends the same event.
- Only objects in attached cells move. In a detached cell the object stands still. When the data of
  the cell stays in memory, the move most likely goes on from there later.
- When the data of the cell is unloaded, the move is gone. No event comes, and a reload does not
  start it again.
- A temporary object that moves into an unloaded cell is unloaded. An actor is not.
- A menu that pauses the game also pauses the move.

## Pushing

An object with a movable body gets a real velocity, the change of place divided by the step time,
and a turning speed in the same way. So it pushes loose bodies, also by turning. When the velocity
would be over the maximum of the body, the body is only placed and does not push. The collision of a
static model stays behind.

Actors and the player in the way are most likely pushed as by any moving body.

## An actor as the moved object

Each update sets the position of the actor and of its collision body. The X and Y tilt are not drawn
on an actor. No step is known that turns off gravity, fall damage, or animation during the move, so
most likely they go on.

## A move in a save

The game saves a running move with its reference, and the move goes on after a load. The save keeps,
as 4-byte little-endian floats:

| Part | Values |
| --- | --- |
| Start position | 3 |
| Start tangent | 3 |
| Start rotation, radians | 3 |
| Target position | 3 |
| Target tangent | 3 |
| Target rotation, radians | 3. The start rotation plus the short way round to the target |
| Speed | 1 |
| Max rotation speed | 1. No cap (0 in the call) is saved as the largest float |
| Progress | 1. The curve parameter t from 0 to 1, not a distance |
| Rotation mode | `uint32`: 0 turns from the start to the target rotation along the move, 1 faces along the path, any other value turns the object towards the rotation 0, 0, 0. `TranslateTo` saves 0, and the spline moves save 1 |

In a `.ess` save this is extra data type 161 on the reference's change form. On load the game
rebuilds the move from these values and adds it back to its cell's moving references.
