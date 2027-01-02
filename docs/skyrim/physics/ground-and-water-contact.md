---
type: Game Behaviour
title: Ground and water contact
description: How the game keeps a character on the ground, which slopes it can walk, how it gets over steps,
  and when it starts and stops swimming.
tags: [engine, movement, collision, water, swimming, game-behaviour]
---

# Ground and water contact

This page describes the game's rules for a character's body against the ground and in water.
They hold for the player and for every NPC. The capsule and the collision queries are on the
[walk mode](../world/walk-mode.md) page.

Lengths are game units. The game's physics uses its own unit: 1 physics unit is 69.99 game
units.

## One kind of ground

The game does not treat the landscape apart from placed objects. Terrain, a wooden dock, a
stair, and a rock are all collision surfaces in one physics world. Every rule below looks at
the surface the body touches, whatever made it.

So the steepness of a surface counts only where the body touches it. A dock that stands over
a steep river bank is walked as a dock. The bank under it does not matter.

One thing differs: the land gives a character no ground material, so it never counts as a stair
([the material of the land](collision-world.md#the-material-of-the-land)).

## Walkable slopes

A surface is walkable ground when it is at most 47 degrees from horizontal. In numbers: the
up part of the surface normal (a unit vector that points straight out of the surface) is at
least cos 47° = 0.682. No game setting changes this value.

The same rule holds going up and going down. A surface steeper than 47 degrees does not
support the body. The character is then not on the ground: gravity pulls it, and the contact
with the steep surface turns that fall into a slide down along it. There is no separate slide
speed. The character is not stopped at the edge of a steep face; it walks into it and slides
back.

A race with the Tilt Front/Back flag (`RACE` `DATA` flag `0x8`) leans its body with the ground
it stands on, by at most 47 degrees forward or back. Tilt Left/Right (`0x10`) adds a sideways
lean. `CartHorseRace` has Tilt Front/Back; humanoid races have neither, so they stay upright.
The lean turns about the feet point: the heading first, then the pitch about the body's own
right axis, then the roll. It is held 5 seconds after the body stops moving and turning. Other
characters never tilt the body, and a step edge counts as a ramp of at most 45 degrees. Foot
placement and paired animations can lean a body of any race
([actor tilt](../actors/actor-tilt.md)).

## Staying on the ground

While a character is on the ground, each update looks straight down from the body for ground,
about 70 game units (1 physics unit) deep.

- Support under the feet: gravity is 1 × world gravity. The controller's gravity multiplier is not
  used on the ground. A move that goes up against the surface is turned into its plane.
- No support, but ground found within the probe: the character stays on the ground. Gravity for that
  update is 4 times stronger (an INI value, default 4), and the movement is turned to follow the
  ground plane. This keeps the body on a downhill slope or a stair going down, instead of stepping
  off into the air.
- Ground found, but steeper than 47 degrees: the character counts as on a too-steep slope and
  slides, as above.
- No ground within the probe: the character starts to fall. Its vertical speed is set to 0, and its
  height is kept as the highest point of the fall.

While walking, the wanted movement has no vertical part. Only gravity, the ground probe, and
collision move the body up or down.

## Steps

The step height is 31 units. It is a fixed value, not a game setting. It grows with the actor's
scale only for an actor without the keyword `ActorTypeNPC` ([size and
scale](character-shapes.md#size-and-scale)). An upright body uses the larger of the step height and
0.75 times its capsule radius.

A contact flatter than the slope limit is ground. Every contact steeper than 47 degrees goes
through the step rule:

```mermaid
flowchart TD
    C[Contact steeper than 47 degrees] --> R{Object is a rigid body?}
    R -- no --> W[Wall]
    R -- yes --> S{Material has the Stair flag?}
    S -- yes --> T[Step]
    S -- no --> H{Contact too high?}
    H -- yes --> W
    H -- no --> N{Player or dragon race, and the<br/>normal points away from the body?}
    N -- yes --> W
    N -- no --> P{Probe hits the same object?}
    P -- no --> T
    P -- yes, a ray on stair material --> T
    P -- yes, otherwise --> W
```

- The Stair flag is a flag on the `MATT` material record. A stair material has no height limit: it
  is a step at any height above the feet.
- For the player and the dragon races, a face that leans downwards, such as the underside of a
  stair, never reaches this rule. So it is never a step, with or without the flag. Other actors do
  not have this limit.
- Without the Stair flag, a contact is too high when it lies more than the step height plus a third
  above the feet. For an upright body that is 41.3 units, whatever its normal. For a long body
  ([character shapes](character-shapes.md#long-bodies)) the body radius is added: 73.1 units for a
  horse.
- The test of the normal works at any height. Only the player and the dragon races have it. Other
  actors use a different kind of body and skip it.
- The probe tests only the touched object. It is level and goes from its origin towards the contact:

| Body | Origin | Height above the feet |
| --- | --- | --- |
| Upright | The capsule's axis | 31 |
| Long | The outer end of the body capsule that is nearer the contact, 103.29 units ahead of or behind a horse's centre | The body radius plus 31: 62.8 for a horse |

- The origin of a long body turns and tilts with it, but the 31 units go straight up. A contact at
  the front of a horse's end capsule, 116 units ahead, lies in front of the origin, so the probe goes
  forward. A contact on the side of the end capsule lies behind it, so the probe goes sideways or
  back.
- The probe has two forms:
  - **The contact names a triangle of a mesh:** a thin capsule of radius 3.5 units. It starts
    straight above or below the contact point, at the height of the table, and goes 33.5 units in
    the probe's direction. It tests only that one triangle.
  - **Any other shape:** a ray that starts at the origin. Its length is the body's radius plus 33.5
    units: 65.3 for a horse. A hit on a part with the Stair flag still gives a step.
- A step is climbed through its normal. The game keeps the normal's horizontal part, sets its up
  part to 1, and makes it unit length again. So the body meets the edge as a ramp and rides up it.
  For an upright face the ramp is exactly 45 degrees. For a face that already leans, it is flatter.
  A step contact also counts as ground support. The support normal is the sum of all supporting
  normals, made unit length: a flat floor and a 45-degree ramp together give 22.5 degrees.
- The climb has no speed limit of its own. An ordinary contact removes the part of the velocity that
  goes into the surface. A step contact keeps the length of the whole velocity and turns it along
  the ramp. The next frames lay the walk in the plane of the support at the full walk speed. When
  the result points up, it becomes a flat velocity: its length ÷ the cosine of the support's angle.
  The table shows a walk of 300 units a second into a 45-degree ramp, without gravity.

| Support | Flat velocity before the contact | Forward | Up |
| --- | --- | --- | --- |
| First contact, on a flat floor | 300 | 212 | 212 |
| Floor and step together | 325 | 230 | 230 |
| Only the step | 424 | 300 | 300 |

- So a body that rests only on the step keeps its full walk speed forward and rises on top of that.
  On an ordinary slope the walk speed is the speed along the slope.
- A body that moves in all three axes, as in swimming or flight, or that an animation moves, gets no
  such stretch.
- A wall pushes the body only along the wall's normal. The rest of the move stays, so the body
  slides along the wall. A steep face gives no support.

Example: a horse's end sphere, of radius 52.7, rolls over an edge up to about 16.8 units high by
its round shape alone. A 25-unit kerb is steeper than 47 degrees where the sphere touches it.
Then the probe at 62.8 units passes over the kerb and hits nothing, so the kerb is a step. A
70-unit rock is hit by the probe, so the rock is a wall, and the horse slides along it.

When one update takes longer than 0.05 seconds and the character moves at 25 units per second
or more, the update is split into 2 equal moves, each with half the velocity and half the
time. The count is 1 + floor(20 × update time), at most 2. A character that stands still, or
whose input and position did not change, always takes 1 move.

## Falling and jumping

World gravity `g` is 686.6 units/s²: 9.81 Havok units per second squared times 69.99125.

| Phase | Gravity |
| --- | --- |
| On the ground, with support | 1 × g |
| On the ground, no support, short cast finds ground | 4 × g |
| In the air, above the highest point so far | 1 × g × the controller multiplier |
| In the air, otherwise | 1.35 × g × the controller multiplier |

A rising jump is always above its highest point so far, so it rises at 1 × g. From the top of the
arc it falls at 1.35 × g. A character that walks off a ledge never rises above the point where it
left the ground, so it falls at 1.35 × g from the first update. The 1.35 is an INI value, default
1.35. Every controller's gravity multiplier is 1; no script, effect, or race changes it.

A jump starts at `sqrt(2 g h)`, where `h` is the jump height (76 units in `Skyrim.esm`) times the
actor's scale ([walk mode](../world/walk-mode.md)). The 47-degree rule decides whether the surface a
falling character lands on is ground.

The player's controller has no top speed. An NPC on the rigid-body controller, the default, moves
at most 50 Havok units/s, about 3500 units/s.

### Wedged in the air

Each update the contacts remove the part of the velocity that goes into them, and the rest is
kept for the next update. So a character wedged between two steep surfaces gains no downward speed.
A character in the air with no state change for more than 1 s, and less than 0.1 units below its
highest point, changes to the ground state at that position. It cannot start falling again until it
has moved more than 0.9144 Havok units (64 units) from there, or jumps.

## Water

### How deep a character is

Each update the game computes the submersion, a fraction from 0 to 1:

```text
submersion = min((water surface - feet height) / H, 1), and 0 when the feet are above water
```

`H` is the height of the actor's bounding box times its scale. Example: a 128-unit tall
character with its feet 96 units under the surface has submersion 96 / 128 = 0.75.

| Submersion | Meaning |
| --- | --- |
| 0.01 or more | In water: wading, splashes, and harmful water apply |
| 0.7 or more | Starts swimming |
| 0.875 or more | Head under water: the breath timer runs |

For a 128-unit character, swimming starts with the feet 89.6 units under the surface, and the
head goes under at 112 units.

### When swimming stops

```mermaid
stateDiagram-v2
    Walking --> Swimming: submersion 0.7 or more
    Falling --> Swimming: submersion 0.7 or more
    Swimming --> Walking: submersion under 0.7 and ground below
    Swimming --> Swimming: no ground below and submersion 0.01 or more
    Swimming --> Falling: no ground below and submersion under 0.01
    Swimming --> Falling: jump while at the surface
```

Depth alone starts swimming, but depth alone never ends it. A swimmer leaves the water only
when it is shallower than 0.7 and has walkable ground below it, found by the same ground
search as walking. The difference between the two rules keeps a swimmer at the edge of deep
water from switching every update. A swimmer that is lifted clear of the water with no ground
under it falls.

### What the hands do in the water

- A [carried light](../formats/lighting.md), such as a torch, comes off when the swimming state
  starts and returns when it ends.
- A drawn weapon stays drawn, and after the swim the actor is ready to attack at once.
- A cast in progress is interrupted when swimming starts.
- A new draw is refused while the actor swims, unless its race has the flag `0x40` (swims) and not
  the flag `0x800` ([race flags](../formats/race-data.md)). Readying a spell counts as a draw.
  `NordRace` and `ArgonianRace` have both flags, so they cannot draw in the water.
- Putting a weapon away is never refused.

### Swimming depth

The swimmer's look pitch turns its swim input. No pitch threshold, game setting, or INI value
takes part. Each physics step the movement input becomes a wanted velocity: forward, side, and
up. Only the swimming state (and flying) keeps the up part. There the wanted velocity is
rotated about the actor's sideways axis by its pitch, unless the pitch is 0.0001 radians or
less. Pitch is positive when the actor looks down, and for the player it is the look pitch:

```text
horizontal = S × cos(pitch)
vertical   = -S × sin(pitch)
```

`S` is the forward speed. The new velocity is the wanted velocity at once. Example: the swim
walk speed in the data is 80.1 units per second. Looking 30 degrees down while moving forward
gives 69.4 forward and 40.05 down. The turn applies to all input, so a swimmer that moves
backwards while looking down goes up. The look pitch keeps its limit of 90 degrees up and down.

A swim clip that carries the body moves it the same way. For a race with the tilt flags, the clip's
motion is first turned by the actor's ground tilt, forward and back. That option is on by default.

After the velocity is set, the submersion decides the rest of the step:

| Submersion | What the step does |
| --- | --- |
| Under 0.7, at the surface | Any upward speed becomes 0. One step of gravity (world gravity times the controller's gravity multiplier, 1 by default, times the step time) is added. A downward speed is kept |
| 0.7 or more, under water | No gravity while the multiplier is exactly 1, and no buoyancy, so a still swimmer keeps its depth |

Each step builds the velocity new from the input, so the old vertical speed is not kept and gravity
never adds up. At 60 frames a second it gives 686.6 / 60 = 11.4 units a second, which is 0.19 units
in a frame.

So a swimmer cannot rise past about 0.7 submersion, and at the surface it sinks slowly back to
that level. For a 128-unit body the feet rest about 89.6 units under the surface. Any pitch
below level starts a dive at once. A swimmer comes back up only by looking up while it moves;
there is no passive rise. NPCs come up through their AI. An actor with the horse keyword has
any downward speed set to 0, so a horse never sinks below the 0.7 level.

No key swims up or down:

| Control | What it does in the water |
| --- | --- |
| Sneak | No dive. The sneak state goes on, but a swimmer does not count as sneaking. It comes out of the water sneaking |
| Jump, pressed | Jumps, only at the surface and only while no sprint is asked for |
| Jump, held | Nothing more than the press |
| Sprint | The graph stays in its swim state |

A jump while at the surface, submersion under 0.7, ends swimming. Its height is
`fJumpHeightMin` (76) × the actor's scale × `fJumpSwimmingMult` (2), 152 units at scale 1, so a
jump at a low quay or a boat lifts the swimmer out of the water. The player may jump while
swimming even when the animation graph refuses the jump action. A jump pressed deeper is not
carried out, and it is not kept for later. Ground below the swimmer makes no difference.

#### Water walkers

An actor whose `WaterWalking` actor value is not 0 follows other rules. Its float level is 0.1
(other actors have about 1.3, and the player 1.6 in one of the two views). A float level below
0.5 picks these rules; for anyone else the float level has no effect. Its reference point is at
the feet, less a small offset of the collision shape.

- While that point is more than 10 units under the surface, gravity pushes it up: each step adds
  gravity × step time to the upward speed. There is no spring and no damping. The speed is new in
  each step, so the push does not add up: 0.19 units a frame at 60 frames a second.
- After each step, the player is put back to 10 units under the surface when it is lower.
- Above that depth no gravity and no push act on it. It moves only by its input, so with a level
  look it keeps its depth.
- It has no ground contact on the water. There is no plane to stand on.
- It counts as at the surface for a jump when the point is within 350 units under the surface.
  The jump uses `fJumpSwimmingMult` as a swimmer's does.

A water walker's movement state is swimming from a submersion of 0.01, not 0.7, while it is not
rising faster than 70 units a second. So the look pitch turns its movement too. Its animation is
the walk; the swim animation starts only at 0.7. When the submersion falls under 0.01 with no
ground below, the swim state ends and it falls.

Example: a 128-unit player walks off a dock. The fall ends when the feet are about 1.3 units deep,
0.01 × 128.

### Getting out onto a shore

A swimmer has the same capsule and touches the same landscape and meshes as a walker. Nothing
special lifts it onto a shore. When it swims into rising ground, ordinary collision pushes the
capsule up along the slope. As the ground rises, the feet rise, the submersion falls under
0.7, the ground search finds ground, and the swimmer walks out.

A shore steeper than 47 degrees gives no ground. A swimmer there stays in the water, and only
a jump at the surface gets it out.
