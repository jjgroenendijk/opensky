---
type: Subsystem
title: Walk mode
description: The fixed-step player capsule over terrain and mesh collision, its settings, who owns horizontal and vertical motion when a behavior graph is attached, gaits, jump, swim, the ground material, collision response, and the walk route benchmark.
tags: [engine, world, terrain, collision, movement, streaming, locomotion]
---

# Walk mode

Fly mode is the default developer camera. `F` (Toggle POV) goes to walk mode (first person), and
then switches first and third person as in the game ([camera
modes](../camera/player-camera.md#camera-modes)). In walk mode a player capsule owns the position
and gravity. Mouse look and WASD with Shift work as in fly mode. `X` and `V` move up and down only
in fly mode. The camera modes and the player body are on the [player camera and
body](../camera/player-camera.md) page.

## Terrain collision

Each exterior cell keeps an immutable height field on the CPU, beside its terrain draws. It comes
from the same data as rendering ([terrain](terrain.md)):

- `LAND` `VHGT` gives 33x33 heights, with the `XCLC` hidden quadrant mask.
- A cell with no `LAND` in a child world that uses its parent's land data takes the parent's
  `LAND` at the same grid cell, as the drawn terrain does.
- After each movement update, a walker that nothing supports and that is more than 30 units below the
  land is [put back on it](../../skyrim/ai/navigation.md#the-height-of-the-ground). A hidden land
  quad has no ground to stand on, but its height still counts here.
- A cell with no `LAND` otherwise gets a flat 33x33 field at the `WRLD` `DNAM` default land height,
  like the drawn fallback plane.
- No `LAND` and no `DNAM` gives no terrain draw and no collision.
- A cell that draws no land, in a "no landscape" world or with every quarter hidden, keeps the
  heights of its `LAND`. The default height is not used there.

Land that is hidden still collides ([collision world](../../skyrim/physics/collision-world.md#land)),
and a sample says that it is hidden. In a "no landscape" world the walk step drops a sample above the
body's head, so the land does not lift a body from below. In a hidden quarter the land lifts it, as
shown land does.

Each 128-unit quad uses the same triangles as the terrain mesh: a south triangle SW, SE, NE and a
north triangle SW, NE, NW, sharing the SW to NE diagonal. A sample picks the triangle, interpolates
height with barycentric weights, and takes the face normal from the same vertices. It never uses
bilinear interpolation. On a saddle quad this matters: the drawn diagonal can be at height 0 where
a bilinear center would be 50.

A ground sample also names the ground's material. Each exterior cell resolves its `LAND` textures
into one `MATT` per terrain vertex: the heaviest-weighted texture at that vertex, from the same
ordered blends the terrain shader uses. A sample reports the material of the nearest of the quad's
four corners. Height blends across a face, but material does not: a surface is one material or the
other ([material types](../physics/material-type.md)).

A world XY maps to its loaded cell by floor division. The exact east or north border belongs to
the neighbor. Distant LOD never gives the player ground.

## Settings

The controller owns the capsule bottom (feet), vertical velocity, the grounded flag, and the
leftover step time. Its settings are fixed when the renderer is set up, from the
[game settings](../scripting/gmst.md) and movement types:

| Setting | Value |
| --- | --- |
| Capsule radius | 18 units |
| Capsule height | 128 units |
| Capsule eye above feet | 112 units, where a teleport places the view. The first-person eye is the `Camera1st` bone, 120.5 units up at rest ([first person](../camera/first-person.md#anchoring-the-rig)), and the third-person camera orbits the `Camera3rd` bone ([player camera](../camera/player-camera.md#third-person-framing)) |
| Walk speed | `fMoveCharWalkBase`, fallback 100 units/s |
| Run speed | `fMoveCharRunBase`, fallback 370 units/s |
| Sprint speed | `NPC_Sprinting_MT` `SPED` forward run, 500 units/s |
| Sneak speed | `NPC_Sneaking_MT` `SPED` forward walk, 47.2 units/s |
| Swim speed | `NPC_Swimming_MT` `SPED` forward walk, 80.1 units/s |
| Jump takeoff | `sqrt(2 g h)`, h = `fJumpHeightMin` × the actor's scale: 323.0 units/s at 76 units |
| Gravity | 686.6 units/s² (9.81 Havok units); 1.35 times while falling ([falling](../../skyrim/physics/ground-and-water-contact.md#falling-and-jumping)) |
| Largest walkable slope | 47 degrees, on the surface the body touches |
| Ground search | 69.99 units (1 physics unit) below the feet |
| Step height | 31 units, or 0.75 × the capsule radius when that is more ([steps](../../skyrim/physics/ground-and-water-contact.md#steps)) |
| Physics step | 1/120 s |
| Longest accepted frame | 0.1 s |

The walk, run, sprint, sneak, and swim speeds are multiplied by the player's height, so a player of
0.95 runs at 351.5 units/s.

The table is for a person. The player and the NPCs share one [size
rule](../../skyrim/physics/character-shapes.md#size-and-scale): the capsule and the step height of a
creature, such as a Vampire Lord, grow with its full scale, and a person's do not. The walk
controller takes the new shape in the first step after a race change, and the feet stay in place.

Movement uses fixed steps. Frame time over 100 ms is dropped, and a remainder under one step carries
over. Horizontal movement uses the level yaw, not the pitch. Diagonals are normalized.

## Input

| Key | Action | Vanilla binding |
| --- | --- | --- |
| W, A, S, D | Move | Same |
| Shift (hold) | Run | OpenSky. Vanilla walks by default and toggles with Caps Lock |
| Option (hold) | Sprint | Alt |
| C | Sneak, a toggle | Ctrl |
| Space | Jump | Same |
| F | Camera mode: fly, first person, third person | F switches first and third person. Fly is an OpenSky developer mode |
| E | Use | Same |

macOS uses Control-click as the secondary click, so Control cannot be held during mouse look. That
is why sneak moved. Sneak is a mode, not a held key, so it stays on when the pointer is released.
Sprint and a pending jump are dropped.

## Who moves the capsule

The game's rules are on [the Skyrim page](../../skyrim/world/walk-mode.md). OpenSky moves every
walker with its own capsule controller and ground tests, described below. A long body such as a
horse searches the world for shapes once per step for all its parts, and reads the ground twice
under each end: where it stands and where it goes. On a marker walk those ground reads share one
search per frame over the body's area. A large static triangle mesh is split into leaves of at most
64 triangles by where the triangles lie, so a test near one point meets few of them. In OpenSky an
actor at a low process level has no package tree and no walk; the [unloaded
actors](../actors/unloaded-actors.md) schedule moves it with no collision.

One bridge is where input, the behavior graph, and the controller meet. Its rules:

- Horizontal motion has exactly one source per fixed step. The bridge picks it and gives the
  controller a displacement, not a velocity or an acceleration. With a planner attached, the
  controller adds no horizontal motion of its own, so no axis is integrated twice.
- Vertical motion belongs to the controller: gravity, ground snap, step support, and the slope rule.
  The bridge may add one jump impulse and may say a step is under water. It cannot integrate height.
- The loop closes through the controller. The feet position, vertical velocity, and grounded flag
  go back to the bridge on the next step and become graph variables.

The horizontal source is the graph's own root motion when the data has any, and the gait speed
root motion path stays, so data that does carry extracted motion drives the capsule.

The path is chosen from the data, not from a measured distance. The clip evaluator reports root
travel only for a clip whose file has extracted motion ([hka
animation](../animation/hka-animation.md)). A clip with extracted motion that stands still for a
step keeps control and reports no travel. An in-place clip never gains control, however far its root
bone drifts. Both hold through a blend.

A speed threshold on the root bone did not work. It was 10 units per second, against a measured
average jitter of about 1. But the test runs per 1/120 s step, so one step where the root moves
0.09 units reads as 10.8 units per second. A few hundred steps of a test route took the wrong path,
and one moved the capsule backwards.

A paused frame does nothing: no graph update, no event, and no movement
([menu mode](../ui/menu-mode.md)).

### Touching other characters

How one character's controller meets another, and pushes it, is on
[character contacts](../physics/character-contacts.md).

## Gaits, jump, and swim

Sneak wins over sprint, which wins over run. Swimming replaces all three. Crouching cancels a
sprint. The gait sets the speed and the graph's `Speed` variable.

The jump key holds one request until a fixed step uses it. A jump needs solid ground. In the air the
request is dropped, not queued, so a held key cannot jump again on landing. The player takes off
when the graph accepts the Jump action, not on a later graph event. Takeoff replaces the vertical
velocity, keeps the horizontal velocity, clears grounded and step support, and raises `JumpUp`.

In the air the horizontal velocity follows the game's rule on the Skyrim page. The share of control
is taken once per frame, in the first fixed step of that frame, and never once per fixed step.
`JumpFall` is raised when the capsule leaves the ground without jumping, and `JumpLand` when the
controller reports ground again.

After a landing the character graph stands, even with `Speed` held at 200. It drops a `moveStart`
that comes before its landing clip ends. So on the step after the graph fires `JumpLandEnd`, the
bridge raises `moveStart` again while the player moves, and `sprintStart` while the player sprints.
Without this, a player who ran off a ledge glides on in the standing pose.

```mermaid
stateDiagram-v2
    Moving: MT_LocomotionType_State
    Falling: JumpFallState
    Landing: JumpLandState
    Standing: MT_Standing_State
    Moving --> Falling: JumpFall or JumpUp
    Falling --> Landing: JumpLand
    Landing --> Standing: JumpLandEnd, the graph's own event
    Standing --> Moving: moveStart, raised on the next step while moving
    note right of Landing: a moveStart here is dropped
```

The re-raise after `JumpLandEnd` is OpenSky's way to match the result of the game's own movement
state change after a landing.

## Speed

Ground, slopes, gravity, swimming, floating, and leaving the water follow the game's rules on the
[ground and water contact](../physics/ground-and-water-contact.md) page. The capsule height is the
body height those rules use.

A mod that changes sneaking changes the sneak speed here, because the movement types are found by
editor ID across the load order.

OpenSky applies the damaging-water rule on the Skyrim page to every resident actor.

## Ground material

The controller reports the `MATT` of the surface underfoot. It is empty in the air, and on a surface
with no material. Three paths set it, one for each way the capsule becomes grounded:

- Snapping to terrain: the material from the ground sample. Terrain wins over a mesh contact here,
  because this path put the feet down.
- A walkable capsule contact: the material of the flattest walkable contact. A floor and the wall
  beside it can both touch the capsule, and only the floor is stood on. A contact with no material
  is skipped, so a decoration with no material does not silence the step.
- Step support: the material of the step contact, so a wooden stair sounds like wood.

[Footstep sounds](../audio/footstep-sounds.md) read it once per frame.

## Collision response

The game's rules for walkable slopes, steps, and staying on the ground are on the
[ground and water contact](../physics/ground-and-water-contact.md) page.

On terrain, grounded motion refuses a face steeper than the slope limit. An allowed rise snaps the
feet to the drawn surface. Gravity and snap keep contact on the way down. A falling player stops
when the feet cross the ground, at the exact sampled height with zero vertical velocity.

Against meshes, the capsule queries the loaded cells' trees with the swept capsule's box ([static
collision](../physics/collision-world.md)). Each step is split into moves no longer than half the
capsule radius, so thin surfaces cannot be skipped. The narrow phase handles triangle meshes, convex
hull faces, boxes, spheres, and capsules. Up to eight of the deepest contacts push the capsule out.
The rest of the motion stays, so the capsule slides along a wall. Steep normals block horizontally.
Walkable normals ground the capsule. A downward contact stops falling, and an upward one stops
rising.

A contact steeper than the slope limit goes through the game's [step
rule](../../skyrim/physics/ground-and-water-contact.md#steps). The game gives a step contact to its
solver as a ramp. OpenSky's collision has no such solver, so it does this in three moves: the move
that the edge blocks, a lift by the height of the ramp, and the rest of the move at the new height.
A low ceiling stops the lift, and the edge then stays a wall. While a step is touched, it holds the
feet where they are.

A flat wall has several triangles, and the probe tests only the touched one. So a triangle that ends
low would count as a step in the middle of a wall. OpenSky drops a step contact when a wall contact
has the same flat direction.

A door or the first scene placement resets the whole controller state before the next step. Moving
bodies collide through the same query ([dynamic bodies](../physics/dynamic-bodies.md)).

## The walk route gate

`WalkPathGateRealDataTests` (`make test PLAN=Perf`) runs a fixed route. Fixed 1/30 s input frames
drive 1/120 s steps from Tamriel cell `(6,-2)` across streamed terrain to Chillfurrow Farm `(7,-3)`,
around fixed waypoints, with small fixed sidesteps when a small static blocks progress. It requires:

- grounded travel with no penetration or fall-through on any active frame;
- at least 16 units of climb on the outside stair before door `0001633D`;
- interior `CELL` `00016204`, two waypoints inside covering 80% of 192 units, and the way back out
  through the paired door `000163A8` to cell `(7,-3)` and the saved return pose;
- a mean physics frame time of at most 33.33 ms (30 fps) in every build. The p95 limit is 33.33 ms
  in Release and two intervals (66.67 ms) in Debug, because the offscreen loop carries Debug
  runtime and scheduler noise.
