---
type: Subsystem
title: Walk mode
description: The fixed-step player capsule over terrain and mesh collision, its settings, who
  owns horizontal and vertical motion when a behavior graph is attached, gaits, jump, swim,
  the ground material, collision response, and the walk route benchmark.
tags: [engine, world, terrain, collision, movement, streaming, locomotion]
---

# Walk mode

Fly mode is the default developer camera. `F` (Toggle POV) goes to walk mode (first person), and
then switches first and third person as in the game ([camera modes](player-camera.md#camera-modes)).
In walk mode a player capsule owns the position and gravity. Mouse look and WASD with Shift work as
in fly mode. `X` and `V` move up and down only in fly mode. The camera modes and the player body are
on the [player camera and body](player-camera.md) page.

## Terrain collision

Each exterior cell keeps an immutable height field on the CPU, beside its terrain draws. It comes
from the same data as rendering ([terrain](terrain.md)):

- `LAND` `VHGT` gives 33x33 heights, with the `XCLC` hidden quadrant mask.
- A cell with no `LAND` in a child world that uses its parent's land data takes the parent's
  `LAND` at the same grid cell, as the drawn terrain does.
- A cell with no `LAND` otherwise gets a flat 33x33 field at the `WRLD` `DNAM` default land height,
  like the drawn fallback plane.
- No `LAND` and no `DNAM` gives no terrain draw and no collision.

Each 128-unit quad uses the same triangles as the terrain mesh: a south triangle SW, SE, NE and a
north triangle SW, NE, NW, sharing the SW to NE diagonal. A sample picks the triangle, interpolates
height with barycentric weights, and takes the face normal from the same vertices. It never uses
bilinear interpolation. On a saddle quad this matters: the drawn diagonal can be at height 0 where
a bilinear center would be 50.

A ground sample also names the ground's material. Each exterior cell resolves its `LAND` textures
into one `MATT` per terrain vertex: the heaviest-weighted texture at that vertex, from the same
ordered blends the terrain shader uses. A sample reports the material of the nearest of the quad's
four corners. Height blends across a face, but material does not: a surface is one material or the
other ([material types](../formats/material-type.md)).

A world XY maps to its loaded cell by floor division. The exact east or north border belongs to
the neighbor. Distant LOD never gives the player ground.

## Settings

The controller owns the capsule bottom (feet), vertical velocity, the grounded flag, and the
leftover step time. Its settings are fixed when the renderer is set up, from the
[game settings](../formats/gmst.md) and movement types:

| Setting | Value |
| --- | --- |
| Capsule radius | 24 units |
| Capsule height | 128 units |
| Capsule eye above feet | 112 units: the third-person pivot. The first-person eye is the `Camera1st` bone, 120.5 units up at rest ([first person](first-person.md#anchoring-the-rig)) |
| Walk speed | `fMoveCharWalkBase`, fallback 100 units/s |
| Run speed | `fMoveCharRunBase`, fallback 370 units/s |
| Sprint speed | `NPC_Sprinting_MT` `SPED` forward run, 500 units/s |
| Sneak speed | `NPC_Sneaking_MT` `SPED` forward walk, 47.2 units/s |
| Swim speed | `NPC_Swimming_MT` `SPED` forward walk, 80.1 units/s |
| Jump takeoff | `sqrt(2 g h)`, h = `fJumpHeightMin` × the actor's scale: 323.0 units/s at 76 units |
| Gravity | 686.6 units/s² (9.81 Havok units); 1.35 times while falling ([falling](ground-and-water-contact.md#falling-and-jumping)) |
| Largest walkable slope | 47 degrees, on the surface the body touches |
| Ground search | 69.99 units (1 physics unit) below the feet |
| Step height | 31 units for the player. An NPC uses 31 × its scale, or 0.75 × its capsule radius when that is more ([steps](ground-and-water-contact.md#steps)) |
| Physics step | 1/120 s |
| Longest accepted frame | 0.1 s |

Movement uses fixed steps. Frame time over 100 ms is dropped, and a remainder under one step carries
over. Horizontal movement uses the level yaw, not the pitch. Diagonals are normalized.

Sprint, sneak, and swim have no game setting. They come from the `MOVT` movement types
([records](../formats/records.md)), found by editor ID across the load order, so a mod that changes
sneaking changes it here. `fMoveCharRunBase` is not in `Skyrim.esm` and falls back to 370, which is
exactly what `NPC_Default_MT` gives as its forward run.

Jump takeoff is derived: `fJumpHeightMin` (76 units in `Skyrim.esm`, 64 built in) is a height, and
reaching height `h` under gravity `g` needs `sqrt(2 g h)`. So the top of the jump stays at the
written height if either value changes. The height is multiplied by the actor's scale (the reference
scale times the NPC height), and by `fJumpSwimmingMult` (2) while swimming. No run or sprint bonus
applies, and `fJumpDoubleMult` is never read. The world gravity is a constant of the program, the
same in every worldspace and interior.

Example: at scale 1 the jump leaves the ground at 323.0 units/s and tops out 76 units up after
0.4705 s. Falling 366 units from there at 1.35 × gravity takes 0.889 s, so the player is 1.36 s in
the air. Running at 370 units/s covers 503 units in that time.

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

In the game, a non-player actor with its 3D loaded is a character rigid body in the physics
simulation, and the floor holds it up through its contacts in the physics step. The player, and an
actor whose race has flag `0x1000000`, use a proxy controller instead
([race data](../formats/race-data.md)). Actors at the Middle-low and Low
[process levels](ai-process-levels.md) have no 3D, so they have no collision shape; their
package moves are simple moves. OpenSky moves every walker with its own capsule controller and
ground tests, described below. A long body such as a horse searches the world for shapes once per
step for all its parts, and reads the ground twice under each end: where it stands and where it
goes. On a marker walk those ground reads share one search per frame over the body's area. A large
static triangle mesh is split into leaves of at most 64 triangles by where the
triangles lie, so a test near one point meets few of them. In OpenSky an actor at a low process
level has no package tree and no walk; the [unloaded actors](unloaded-actors.md) schedule
moves it with no collision.

One bridge is where input, the behavior graph, and the controller meet. Its rules:

- Horizontal motion has exactly one source per fixed step. The bridge picks it and gives the
  controller a displacement, not a velocity or an acceleration. With a planner attached, the
  controller adds no horizontal motion of its own, so no axis is integrated twice.
- Vertical motion belongs to the controller: gravity, ground snap, step support, and the slope rule.
  The bridge may add one jump impulse and may say a step is under water. It cannot integrate height.
- The loop closes through the controller. The feet position, vertical velocity, and grounded flag
  go back to the bridge on the next step and become graph variables.

The horizontal source is the graph's own root motion when the data has any, and the gait speed
otherwise. Vanilla always takes the second path, and that is measured: none of the 2,654 HKX files
under `meshes\actors\character\` contains an `hkaAnimatedReferenceFrame`, and every
`hkaSplineCompressedAnimation` in the movement clips leaves `m_extractedMotion` null. Skyrim's
movement clips animate in place, and the engine supplies the travel. Driving `mt_behavior.hkx` for
three seconds of walking moves the root bone 0.04 units in total. That is jitter, not movement. The
root motion path stays, so data that does carry extracted motion drives the capsule.

The path is chosen from the data, not from a measured distance. The clip evaluator reports root
travel only for a clip whose file has extracted motion ([hka animation](../formats/hka-animation.md)).
A clip with extracted motion that stands still for a step keeps control and reports no travel. An
in-place clip never gains control, however far its root bone drifts. Both hold through a blend.

A speed threshold on the root bone did not work. It was 10 units per second, against a measured
average jitter of about 1. But the test runs per 1/120 s step, so one step where the root moves
0.09 units reads as 10.8 units per second. A few hundred steps of a test route took the wrong path,
and one moved the capsule backwards.

A paused frame does nothing: no graph update, no event, and no movement
([menu mode](menu-mode.md)).

### Touching other characters

How one character's controller meets another, and pushes it, is on
[character contacts](character-contacts.md).

## Gaits, jump, and swim

Sneak wins over sprint, which wins over run. Swimming replaces all three. Crouching cancels a
sprint. The gait sets the speed and the graph's `Speed` variable.

The jump key holds one request until a fixed step uses it. A jump needs solid ground. In the air the
request is dropped, not queued, so a held key cannot jump again on landing. The player takes off
when the graph accepts the Jump action, not on a later graph event. Takeoff replaces the vertical
velocity, keeps the horizontal velocity, clears grounded and step support, and raises `JumpUp`.

In the air the character keeps some control. Each controller update moves the horizontal velocity
30 % of the way toward the wanted velocity: the input direction at the ground speed. The share
is `fJumpMoveMult` × 1 + `fJumpMoveBase`, built-in 0.3 and 0, not in `Skyrim.esm`. So a player who
holds forward keeps the run speed, and one who lets go slows by 30 % per update. The game runs one
controller update per frame above 20 frames a second, so the share depends on the frame rate.
OpenSky applies it once per 1/60 s of physics time. `JumpFall` is raised when
the capsule leaves the ground without jumping, and `JumpLand` when the controller reports ground
again.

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

In the game a character runs on after a landing. How it gets there is only partly known
([locomotion graph](locomotion-graph.md#how-the-game-drives-the-graph)): the landing itself
sends only the land action, and the move-start action comes when the game's own movement state
changes to moving. What changes that state after a landing was not found, so the re-raise after
`JumpLandEnd` is OpenSky's way to match the result.

Water height is `CELL` `XCLW` over the worldspace default ([sky and water](sky-water.md)).
Interiors report none: a vanilla interior places its water as geometry, not as a plane.

Ground, slopes, gravity, swimming, floating, and leaving the water follow the game's rules on the
[ground and water contact](ground-and-water-contact.md) page. The capsule height is the
body height those rules use. OpenSky adds three things of its own:

- [WARNING] A step attempt of its own (collision response, below) instead of the game's probe,
  which turns a contact into a 45-degree ramp ([steps](ground-and-water-contact.md#steps)).
- A rising swimmer stops when its float point reaches the 10-unit rest depth, instead of
  passing it. Above that depth, where the game adds no push, gravity pulls it back down. So a
  swimmer settles at the rest depth instead of bobbing.
- While swimming, sneak dives and a held jump key swims up. A jump press with the float point
  within 350 units of the surface jumps out instead.

The player's float level is 1.3 in first person and 1.6 in third person.

## Speed

Worn armour weight slows the player's run and sprint, but never below the walk; the walk keeps
its speed. The weight is the armour weight after perks.
The factor is `1 - effect x (min(weight, fMoveWeightMax) + fMoveWeightMin) / (fMoveWeightMax -
fMoveWeightMin)`. The effect is `fMoveEncumEffect` (0.3) with a weapon drawn, and
`fMoveEncumEffectNoWeapon` (0.15) without one. No plugin sets `fMoveWeightMin`, so it is 0. For
example, 115 weight with a sword drawn leaves 70% of the run speed. The `SpeedMult` actor value
scales every gait first: 120 moves at 1.2 times, and 0 counts as 100. NPCs follow the same rules
([navigation](navigation.md#npc-path-following)).

An NPC turns at its movement type's rotate speed, else at `fActorDefaultTurningSpeed` radians a
second ([navigation](navigation.md#npc-path-following)). A package with a preferred fast
walk or jog moves at walk + (run - walk) x `fFastWalkInterpolationBetweenWalkAndRun` (0.15) or
`fJogInterpolationBetweenWalkAndRun` (0.65).

## Breath and drowning

An actor is under water while at least 0.875 of its height, measured from the feet, is below the
water surface. Each frame under water, the breath drops by the frame time. In any frame that is
not under water, the breath is full again at once; there is no refill rate. The breath also stays
full while the `Water Breathing` actor value is above 0, which a water breathing effect or the
Argonian racial ability raises, and while the player is in god mode. A race that swims but neither
walks nor flies loses breath out of water instead. The settings come from the CK wiki
"Category:Settings" page (<https://ck.uesp.net/wiki/Category:Settings>):

| Setting | Meaning | Value |
| --- | --- | --- |
| `fActorSwimBreathBase` | seconds of breath, before the next term | 10, the program default; `Skyrim.esm` does not set it |
| `fActorSwimBreathMult` | adds 50 times its value in seconds | 0.2 in `Skyrim.esm`, so 10 more seconds |
| `fActorSwimBreathDamage` | fraction of base health lost each second | 0.08 in `Skyrim.esm` |

The breath lasts 10 + 50 x 0.2 = 20 seconds; the factor 50 is fixed in the program. The breath
stops at 0. Only the player drowns: an actor that is not the player takes no damage at 0 breath.

### Drowning

Each frame at 0 breath, the player loses the whole-number base `Health` x 0.08 x the frame
seconds, scaled by the difficulty's damage-taken multiplier. Example: with 100 base health, a 26
second dive costs 6 seconds at 8 health a second, which is 48 health at the Adept difficulty. In
god mode the player loses nothing. Each damage frame also starts a
[pain reaction](hit-reactions.md#pain-reaction), without a spoken line.

The drowning sound `NPCHumanDrowning` is an `SNDR` that plays one of its 3 files once, in 3D at
the player. Each frame at 0 breath, a new one starts when the last has ended, so the clips play
one after another with no gap and no timer. Nothing stops a clip early: surfacing, water
breathing, and death let it finish. It is cut off only when the player's object is removed.

### Other water reactions

- An actor with an AI process, the player included, that is alive and not water walking, and
  that rises above the 0.875 line after at least 4 s of one unbroken stay below it, says a
  random `LWBS` leave-water-breath line whose conditions pass, a gasp, with the player as target.
  The timer goes back to 0 whenever the actor is above the line. The 4 s is fixed in the program.
  There is no chance roll and no cooldown. The line is dropped while the actor's voice plays.
- An actor splashes when it falls into water. Each frame all of these must hold: it is not water
  walking; it is newly wet, with a submerged share of 0.01 or more after drying below 0.01 since
  its last splash; the share is still below 0.7; it has been in the air for more than 0.5 s; it
  moves down faster than 1 Havok unit a second, about 70 game units a second; and it has 3D.
  The player splashes too.
  - It plays `CWaterHumanoid` at the actor. The volume is `x^3`, with `x = 0.02 x` the fall speed
    in Havok units a second, at most 1, so full volume needs about 3500 game units a second.
  - When the cell's [water type](../formats/water.md#water-type) is not damaging, it shows
    `sSplashParticles` at the actor's x and y and the water height, at scale 1, with a random
    yaw, for 1 s.
  - The size is the radius of the world bound of the actor's current 3D; the player in first
    person uses the first-person model. A size above `fSplashSoundHeavy` (35) plays
    `CWaterLarge` at particle scale 1, above `fSplashSoundMedium` (20) `CWaterMedium` at 0.75,
    and above 5 `CWaterSmall` at 0.4. The 5 is fixed in the program. At 5 or less no sound plays,
    but the particle still shows, at scale 1.
  - That size sound and a second particle, with a random yaw, go at the actor's feet: its x, y,
    and foot height, not the water height. The second particle shows only when the player's
    cell water is not damaging. A water ripple of size 0.01 starts at the same point.
  - Example: an NPC whose bound radius is 60 jumps off a dock and enters the water falling at
    350 units a second, 5 Havok units a second. It plays `CWaterHumanoid` at volume
    `0.1^3 = 0.001` and `CWaterLarge`, with two particles at scale 1. Wading in slowly
    plays nothing, because the actor is not in the air.
- In damaging water, an actor loses the water type's damage value x the frame seconds of health
  each frame. Any wetness of 1 % of its height or more counts, and water walking stops it. The
  player and NPCs alike lose it, scaled by the difficulty: the damage taken by the player, or the
  damage dealt by the player to an NPC. The player loses nothing in god mode or as a ghost; the
  player's base Invulnerable flag is not read. An NPC loses nothing with the base `ACBS`
  Invulnerable flag (0x80000000), or as a ghost (base flag 0x20000000, or set by a script). No
  actor loses health during a kill move. Essential and protected actors are not spared. Water
  breathing does not help. The loss has no attacker, so it gives no kill credit and no `OnHit`.
  When the damage x the frame seconds is above 0, a
  [pain reaction](hit-reactions.md#pain-reaction) with the Hit line follows, also for a spared
  actor. Example: at the Adept difficulty, whose multiplier is 1, water with damage 20
  costs the player 20 health a second.
  OpenSky applies this rule to every resident actor.
- An actor that is not the player and loses breath starts a surface package when its breath
  after this frame is below 1.5 x (water height - foot height) / swim speed + 1 seconds. The
  swim speed is the race's swim movement type's forward walk speed, walking or running, times
  the reference scale and |`SpeedMult`| / 100; a `SpeedMult` of 0 counts as 100. The test runs
  each frame, only while the breath after this frame is still 0 or more. It is skipped for a
  race that only swims and for an actor already surfacing. The package is put on top of the
  actor's packages. It walks the actor to the point 25 units above the surface at its x and y,
  radius 25, and asks for the path again whenever it ends or fails; the swim movement pitches
  the actor up along it. It ends when the breath is full, which is the frame the actor rises
  above the 0.875 line. Water breathing keeps the breath full, so it never starts. Example: at
  2.5 s of breath left, 300 units deep, with a swim speed of 120, the threshold is
  1.5 x 2.5 + 1 = 4.75 s, so the actor heads up. OpenSky takes the swim speed from the walk
  settings, not from the race's swim movement type, and tracks every resident actor that is wet.

## Ground material

The controller reports the `MATT` of the surface underfoot. It is empty in the air, and on a surface
with no material. Three paths set it, one for each way the capsule becomes grounded:

- Snapping to terrain: the material from the ground sample. Terrain wins over a mesh contact here,
  because this path put the feet down.
- A walkable capsule contact: the material of the flattest walkable contact. A floor and the wall
  beside it can both touch the capsule, and only the floor is stood on. A contact with no material
  is skipped, so a decoration with no material does not silence the step.
- Step support: the material the step probe landed on, so a wooden stair sounds like wood.

[Footstep sounds](footstep-sounds.md) read it once per frame.

## Collision response

The game's rules for walkable slopes, steps, and staying on the ground are on the
[ground and water contact](ground-and-water-contact.md) page.

On terrain, grounded motion refuses a face steeper than the slope limit. An allowed rise snaps the
feet to the drawn surface. Gravity and snap keep contact on the way down. A falling player stops
when the feet cross the ground, at the exact sampled height with zero vertical velocity.

Against meshes, the capsule queries the loaded cells' trees with the swept capsule's box
([static collision](collision-world.md)). Each step is split into moves no longer than half
the capsule radius, so thin surfaces cannot be skipped. The narrow phase handles triangle meshes,
convex hull faces, boxes, spheres, and capsules. Up to eight of the deepest contacts push the
capsule out. The rest of the motion stays, so the capsule slides along a wall. Steep normals block
horizontally. Walkable normals ground the capsule. A downward contact stops falling, and an upward
one stops rising.

A blocked grounded move gets one step attempt. A probe looks ahead and down for a surface no
steeper than the slope limit, so a riser cannot count as support. The controller checks for the
clearance up to the tread, at least the step height, moves over the obstacle, and keeps the tread
as support until the capsule's center reaches it. A low ceiling fails the check, and the wall
response wins. The same probe crosses from terrain to a mesh stair.

The game's step rule decides which treads count:

- A tread up to the step height above the feet is a step. Below that height the game's probe,
  31 units up, passes over the edge and finds nothing.
- A higher tread is a step only when its `MATT` material has the Stair flag, and only up to
  41.3 units above the feet.
- Anything higher is a wall.

Example: a tread 34 units above the feet is a wall on `MaterialWoodMedium` and a step on
`MaterialStairsWood`, which has the Stair flag. A tread 44 units up is a wall on both.

The plank stair from the Riften canal to the market has `MaterialWoodMedium` collision, with no
Stair flag. Marise walks up it to her stall at 8:00 with the 31-unit step height.

A door or the first scene placement resets the whole controller state before the next step. Moving
bodies collide through the same query ([dynamic bodies](dynamic-bodies.md)).

## Border regions

A border region is a `REGN` with record flag `0x40` (xEdit "Border Region") in the current
worldspace. Its `RPLD` outline is the edge of the playable world: `BorderRegionSkyrim` rings
Tamriel with 173 points. A walk step that would take the player from inside an outline to
outside every outline does not move sideways, and the HUD shows
`sPlayerLeavingBorderRegion` ("You cannot go that way.") once each time the edge first holds
the player. A worldspace without border regions, and a player who is already outside, move
freely. A mount is not held yet.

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
