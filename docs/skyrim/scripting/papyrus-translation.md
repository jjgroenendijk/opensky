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

Both kinds of move use one curve, a cubic Hermite curve. It goes from the start $`S`$ to the target
$`E`$. A tangent is the direction and strength with which the curve leaves $`S`$ or reaches $`E`$.
With the start tangent $`A`$, the end tangent $`B`$, and the progress $`t`$ from 0 to 1:

```math
P(t) = (2t^3 - 3t^2 + 1)\,S + (t^3 - 2t^2 + t)\,A + (3t^2 - 2t^3)\,E + (t^3 - t^2)\,B
```

| Move | $`A`$ | $`B`$ | Rotation mode |
| --- | --- | --- | --- |
| `TranslateTo`, `TranslateToRef` | 0 | 0 | 0 |
| The spline moves | The magnitude times the forward direction of the start rotation | The magnitude times the forward direction of the target rotation | 1 |

- Forward is the drawn +Y axis of the object after all three angles, with $`X`$, $`Y`$, and $`Z`$ as
  its angles:

  ```math
  \mathrm{forward} = \begin{pmatrix}
  \cos Y \sin Z \\
  \cos X \cos Z + \sin X \sin Y \sin Z \\
  -\sin X \cos Z + \cos X \sin Y \sin Z
  \end{pmatrix}
  ```

  Example: X -30° and Z 90° give (1, 0, 0), so this object has no slope.
- With tangents of 0 the path is a straight line.
- **Height.** When the square of the flat distance from start to target is over 0.001, the height
  does not follow the curve. It goes from the start height to the target height by the flat share.
  Only a nearly vertical move uses the curve for its height. The flat share is the projection of the
  flat place $`P`$ on the line from $`S`$ to $`E`$:

  ```math
  \mathrm{share} = \frac{(P_x - S_x)(E_x - S_x) + (P_y - S_y)(E_y - S_y)}
  {(E_x - S_x)^2 + (E_y - S_y)^2}
  ```

  It is not limited to 0 to 1. A spline that swings behind its start goes past the start height.
- `SplineTranslateToRefNode` is the same move. It reads the world position and rotation of the node
  once, at the call. When the node moves later, the target stays. The node's scale plays no part. A
  node with a Y angle of ±90° gives $`Z = 0`$, and $`X`$ takes the whole turn.

## Speed

The speed is nearly constant along the path, so $`t`$ does not grow evenly. Each update looks for
the next point on the curve at a straight distance of one step $`d`$ from the curve point at the
present progress. The object's real place is not used. With the speed $`v`$ and the frame time
$`\Delta t`$:

```math
d = \max(v \cdot \Delta t,\ 0.05)
```

1. The range goes from the present $`t`$ to 1. The first guess is $`t + 1.5 \cdot d / L`$, limited
   to the range. $`L`$ is the straight distance from start to target.
2. A guess at 0.9 to 1.1 steps is taken.
3. A nearer guess becomes the low end of the range, and a farther one the high end. The next guess
   is the middle of the range.

The move ends when a guess that is still too near lies at the end of the range: at $`t = 1 - w`$,
with the small width $`w`$:

```math
w = \mathrm{clamp}\left(0.1 \cdot \frac{d}{L} \cdot f,\ 0.0001,\ 0.1\right)
```

The factor $`f`$ is 0.1 when the target is more than one step away in a straight line, and otherwise
0.01. The object is then put exactly on the target. A curve that passes near its target early does
not end there.

Example: 100 units a second at 60 frames a second gives about 1.67 units a frame.

- A speed of 0 or below is no error: the object creeps on by 0.05 units a frame.
- With the target equal to the start, the move ends at the first update.

## Rotation

- **Mode 0.** The angle is the start angle plus the short way round times $`3t^2 - 2t^3`$. On a
  straight move this is the share of the distance that is done, so the object turns evenly.
- **Mode 1.** The object faces along the path, with its sides level. It turns to the target rotation
  only after it has arrived. The slope uses the same height rule as the path. All three angles are
  written, for the heading $`h`$ and the slope $`s`$ of the path:

  ```math
  \begin{aligned}
  X &= -\mathrm{atan2}(\sin s \cos h,\ \cos s) \\
  Y &= \arcsin(\sin s \sin h) \\
  Z &= \mathrm{atan2}(\cos s \sin h,\ \cos h)
  \end{aligned}
  ```

  | Heading $`h`$ | Slope $`s`$ | $`X`$ | $`Y`$ | $`Z`$ |
  | --- | --- | --- | --- | --- |
  | 0° | 30° | -30° | 0° | 0° |
  | 45° | 30° | -22.2° | 20.7° | 40.9° |
  | 90° | 30° | 0° | 30° | 90° |
  | 180° | 30° | 30° | 0° | 180° |

  On an exactly vertical path all three angles are 0 [likely].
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
| `OnTranslationAlmostComplete` | $`t`$ passes 0.9. This is a share, not a time. On a straight move it is 97.2 % of the distance |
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
| A new move | Replaces the old one, from the present place, with no event for the old one |
| A new move that fails with no 3D or no cell | `OnTranslationFailed` comes for the call, and the old move stays. Any other failure removes it |
| `SetPosition` | The next update puts the object back on the path |
| `SetAngle` | The object turns back, within the cap |
| `MoveTo`, `Reset`, same cell | The next update puts the object back on the path |
| `MoveTo`, `Reset`, other cell | With 3D the object goes on along the old coordinates in the new cell. Without 3D it stands still, and the move data stays |
| `Disable` | The move goes on unseen, and its events come at the normal times |
| `Enable` | The object appears at the present point of the path |
| `Delete` | The move goes on unseen while the reference exists, and `OnTranslationComplete` can still come. When the reference is erased, the move is gone with no event |
| Death, or a grab by the player | Each update puts the object back on the path [likely] |

An update tests only that the reference is in memory and has a move. The place always comes from the
curve, so every outside change is written over. None of these calls sends a translation event.

The calls have errors of their own in the script log: "cannot be moved", "cannot be rotated",
"Cannot move a None object", "Cannot reset a None object", "Cannot move the player because they are
dead", and "Cannot rotate the player because they are dead".

## No 3D, cells, and menus

- With no 3D or no parent cell at the call, `OnTranslationFailed` is sent, and the script log says
  "Failed to setup moving reference because it has no parent cell or no 3D". Any other failure logs
  "Failed to setup moving reference" and sends the same event.
- Only objects in attached cells move. In a detached cell the object stands still. When the data of
  the cell stays in memory, the move goes on from there when the cell is fully attached again, even
  before the model is there.
- An object that crosses into another exterior cell changes its cell at once.
- When the data of the cell is unloaded, the move is gone. No event comes, and a reload does not
  start it again.
- A temporary object that moves into an unloaded cell is unloaded. An actor is not.
- A menu that pauses the game also pauses the move.

## Pushing

The motion type of the body decides: the one of the model, or the one a script set later. The type
of the record does not count.

| Body | During a move |
| --- | --- |
| Keyframed, such as an animated static | It gets a real velocity, the change of place divided by the step time, and a turning speed in the same way. So it pushes loose bodies, also by turning |
| Fixed, a normal static | It is not moved. The collision stays behind |
| Freely moving, such as clutter | The move does not drive it, and the body sets the place of the model. A script should set the keyframed motion type first |

When the velocity would be over the maximum of the body, the body is only placed and does not push.
When it moves by about 0.07 units or less and turns by 0.002 radians or less, its velocity is 0.

Actors and the player in the way are most likely pushed as by any moving body.

## An actor as the moved object

Each update sets the position of the actor and of its collision body, and sets the velocity of the
body to 0. So a moved actor gives loose bodies no push speed. The X and Y tilt are not drawn on an
actor. The move does not turn off gravity, the falling state, or the AI, so they go on, and each
update writes over the place they give. [likely]

**Fall damage [likely].** The game remembers the greatest height since the actor lost the ground.
A move does not change this height, and an actor with no ground within about 70 units counts as in
the air. So the whole drop from the highest point counts, also the part that a script moved. A move
that stops in the air drops the actor. After 1 s in the air with a drop under 0.1 units the measure
starts again.

```math
\mathrm{damage} =
\bigl((\mathrm{fall} - \mathrm{minimum}) \cdot \mathrm{multiplier}\bigr)^{\mathrm{exponent}}
```

| Actor | Minimum | Multiplier | Exponent |
| --- | --- | --- | --- |
| Player | 600 | 0.1 | 1.45 |
| NPC | 450 | 0.1 | 1.65 |

Example: a move takes an actor down 1,000 units through the air. An NPC takes about 744, and the
player about 210. An actor at least 70 % under water takes nothing. One more mark on an actor stops
fall damage; what sets it is [unknown].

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
| Target rotation, radians | 3. `TranslateTo` saves the start rotation plus the short way round to the target. The spline moves save the angles as given |
| Speed | 1 |
| Max rotation speed | 1. No cap (0 in the call) is saved as the largest float |
| Progress | 1. The curve parameter $`t`$ from 0 to 1, not a distance |
| Rotation mode | `uint32`: 0 turns from the start to the target rotation along the move, 1 faces along the path, any other value turns the object towards the rotation 0, 0, 0. `TranslateTo` saves 0, and the spline moves save 1 |

In a `.ess` save this is extra data type 161 on the reference's change form. On load the game
rebuilds the move from these values and adds it back to its cell's moving references.
