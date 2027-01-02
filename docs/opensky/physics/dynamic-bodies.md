---
type: Subsystem
title: Dynamic rigid bodies
description: Which Havok bodies simulate in OpenSky, the convex collider, the fixed-step integrator and contact solver, sleep, the player's shove, and how bodies stream and persist.
tags: [engine, world, physics, havok, collision, streaming]
---

# Dynamic rigid bodies

The game's behaviour is on [the Skyrim page](../../skyrim/physics/dynamic-bodies.md).

Movable clutter in loaded cells becomes simulated rigid bodies. They run on the player's 1/120 s
step, collide with the [static collision world](collision-world.md), the
[terrain](collision-world.md#terrain), and each other,
are pushed by the player, and are saved where they come to rest.

Contacts, between two bodies as well, and shape sweeps are on the
[dynamic body contacts](dynamic-narrowphase.md) page, and drawing on the
[drawing moving bodies](dynamic-body-drawing.md) page. The same step also solves a
ragdoll's joints ([ragdoll joint solver](ragdoll-solver.md)).

## Which bodies simulate

A body simulates only with a motion number that moves and a positive, finite mass
([motion numbers](../../skyrim/formats/nif-rigid-body.md#a-body-is-simulated-when-it-has-mass)). An
unknown byte becomes static.

The cell build sends each player-solid `bhkRigidBody` to one of two places:

| Condition | Goes to |
| --- | --- |
| Simulated, the reference has a `ReferenceKey`, and a convex volume survives | The cell's dynamic bodies |
| Anything else | The static collision set |

Four rules keep this from taking geometry out of the world:

- A body with no runtime key stays static. So the collision-only build (`openskycli collision`)
  reports the same shapes it always did. A build flag can also turn the split off for such tools.
- Only the simulated bodies of a model leave the static set. A model often mixes the two: a shelf
  whose board is fixed and whose contents are not. Moving the whole model would take the shelf.
- A model with a joint that the solver does not know stays static. A hanging rack with its joint
  ignored would fall out of the world.

A static (`STAT`) base never simulates, even where its mesh has a simulated body, such as
wall-mounted antlers. A script's `SetMotionType` still wins.

A reference without joints becomes one rigid body, because it has one key, one placement, and one
transform to save. Its simulated bodies are welded: masses add, the center of mass is their
mass-weighted mean, and every shape joins the collider.

### Objects with joints

A model whose moving bodies have joints, such as a hanging sign, becomes one body for each moving
node. All of them have the key of the reference, and a part number keeps them apart. The
[joint solver](ragdoll-solver.md) of the ragdolls holds them together.

- A fixed body at the end of a joint joins as an anchor: no shape, always at rest, and too heavy for
  a joint to move. Its shapes stay in the static set.
- The bodies of one object never touch each other, because they share a collision group.
- Only a body on the root node moves the reference itself. It gives the draw offset, and the
  transform that is saved when the object rests.
- An object that physics moved keeps the pose of each body while its cell is not loaded and in a
  save. The store gets them when the cell leaves, and gives them back once when it loads.
- The other moving nodes are drawn through a copy of the mesh that is skinned to its own nodes, as
  the wheels of a [cart](../world/vehicles.md) are.
- A [breakable joint](../../skyrim/formats/nif-rigid-body.md#constraints) adds up the impulses of two
  steps, because the game solves half as often, and compares the sum with the threshold.
- A towed cart has no loose bodies. Its tow rig moves it.

Units convert once, when the body is defined. Lengths are Skyrim units, time is seconds, mass is
kilograms, and gravity is the world gravity, 686.6 units/s² (9.81 Havok units), times the body's
own gravity factor. The controller's 1.35 and 4 factors do not apply to bodies. A Havok field in
meters converts by the Havok scale factor, and the inertia tensor, which carries length squared,
by its square. A tensor that does not invert cleanly is replaced by a solid box with the
collider's size, because a bad tensor makes a body spin without limit.

## The collider

A simulated body is always convex, so contacts can use closed-form math. There are two kinds:

| Kind | Covers |
| --- | --- |
| Radial: a segment and a radius | `bhkSphereShape` (the segment is a point) and `bhkCapsuleShape` |
| Hull: points and planes | `bhkBoxShape` and `bhkConvexVerticesShape` |

A dynamic body whose shape is a triangle mesh becomes that mesh's axis-aligned box. This is the one
lossy step. A concave collider means nothing to this solver, and a wrongly shaped body is better
than one that falls through a floor.

Hull planes come from the decoder's triangle connections. They are turned to face away from the
point cloud's center, because those connections do not promise a consistent winding. Repeated
faces (a hull repeats a face once per triangle on it) are merged. Fewer than four distinct planes
cannot enclose a volume, and give no body.

Every volume is expressed relative to the body's center of mass, which the solver integrates
around. The reference's own origin is recovered from it for saving and drawing.

The body also keeps its original shapes. Placed at the body's current pose, they are normal static
collision shapes. So the player capsule, the use-key ray, and shape sweeps see moving clutter with
the queries they already run.

## One step

One solver step is one fixed step of the walk controller, so the capsule and the clutter share a
clock. Inside a step:

1. Gravity and damping change the velocities, capped at the body's own limits, or at defaults when
   the file's are missing or unreasonable.
2. The step splits into substeps small enough that no body moves too far in one, up to a maximum
   count. Motion past what those substeps cover is thrown away. That is the guard against
   tunneling: a body cannot cross a wall it never had a substep inside.
3. Each substep finds contacts and solves them with accumulated sequential impulses over a fixed
   number of passes. The normal impulse never goes negative. Friction is limited by the normal
   impulse so far. A contact starts a little above the surface, so it lets the body close that gap
   first. Without this the body would hang there. The static shapes near a body are looked up once
   per step, in a box widened by the step's travel. Each substep keeps the shapes its bounds
   overlap, and looks up again only when the body has left that box, so the contacts do not change.
4. The solved velocities move the poses. The move comes after the solve, because gravity has just
   added a speed that the contacts must take away first. When it came before, a resting body sank a
   little in every step and was pushed out along the contact normal. On a tilted contact, that
   carried it sideways for as long as it was awake: a plate in the farmhouse slid off its shelf.
5. Penetration that is left is pushed out of the positions, not the velocities. A first version
   used the textbook Baumgarte velocity bias. That leaves a resting body with an upward velocity
   fighting gravity forever, so it never stays in place.
6. A body that comes to rest stops being integrated. An impulse wakes it, and so does contact with
   a body that is awake. That is how a pushed crate knocks over the one beside it.

### One penetration is corrected once

Corrections are added up per body. Each contact is measured against how far its body has already
moved. A sample makes one contact per nearby placed shape, so a hull corner in a shelf often makes
a dozen contacts with the same normal and depth. Applying each in turn moved the body a dozen
times its real penetration: a crate left a shelf at six units per substep, and another was shot
118 units through a floor in one step. A limit of 1.5 units per substep also applies, so clutter
placed deep inside a shelf climbs out over several steps instead of being launched.

### Rest

The rule is the game's: two checks of the pose, whole islands, and a brake on slow bodies ([how
bodies come to rest](../../skyrim/physics/rest.md)). The islands are found again in every step from
the contacts, the joints, and the script links of that step.

The brake acts after each solver iteration. The game makes 240 iterations in a second, and this
solver makes more. So its factor is raised to the share of time that one iteration stands for, and a
slow body loses the same speed in a second. Only a body in contact or in a ragdoll is braked, because
the speed that one step of gravity gives here is under the limit of the brake.

The impulse and position steps skip sleeping bodies. Velocity written into a body that is not
integrated would wait and fire when something wakes it.

### Determinism

Bodies live in an array sorted by `ReferenceKey`, not in a dictionary, whose order depends on
hashing. Contacts are made in body order and solved in list order for a fixed number of passes. So
the same inputs give bit-identical results.

A pose that becomes non-finite is reverted, its velocities are zeroed, and it is counted. A
non-zero count is a bug.

## The player's shove

The player capsule is a character controller with no mass, so the shove is modelled, not solved. A
body whose collider overlaps the capsule gets an impulse along the flat direction from the capsule
to the body. Its size comes from the player's horizontal speed, the body's mass, and an efficiency
of 0.175. A walking person braces, and does not pass on the whole stride. Only the part of the walk
that goes into the body counts, so walking away from a crate does not drag it.

The factor from the game's table (see the Skyrim page) scales the push. The 0.175 is OpenSky's: with
the clutter factor of 2 a body takes 0.35 of the player's momentum.

The speed comes from how far the capsule moved since the last frame. A frame faster than a set
limit was a teleport, such as a door or a camera reset, and gives no shove.

A dropped item needs no special path. The next build places the spawned reference like any other,
and if its model has a simulated body, it falls and settles. A model without collision stays where
it was placed.

## Streaming

The streamer compares the loaded cells with the bodies once per frame. A new or rebuilt cell hands
over its placements. A cell that is gone has its bodies removed. So coverage changes, doors, and
world state rebuilds all work without knowing about physics. Cells are visited in a fixed order.

A body has two cell identities:

- The placing cell never changes. It is the scene and world state bucket that wrote the `REFR`.
- The occupied cell is the exterior cell holding the live reference origin. It is recomputed after
  each step with the grid's floor rule. Interiors keep one identity.

Removing a cell retires the bodies that occupy it. So a barrel that rolled into a loaded neighbor
keeps moving after its placing cell unloads, and disappears when the neighbor unloads. A body that
is already known keeps its live pose and velocity through a rebuild, so a world state change
unrelated to physics cannot teleport it.

## After a loading screen

The bodies settle as the game's do ([settling behind a loading
screen](../../skyrim/physics/rest.md#settling-behind-a-loading-screen)). The end of a covered move
starts an arrival. While the arrival waits, no body is stepped. It waits until an interior is in, or
until every near cell is in and drawn. Without this, a body near the edge of the first cell would
fall through land that is not loaded yet.

Then the run happens in one tick, before the view fades in. A body that skips it gets almost no
inverse mass and is put back after each step, so the others lean on it as on a wall. The ragdolls
run in the same tick, each with its own solver.

## Saving

Saving uses the existing transform component. In the step a body falls asleep, its resting pose is
recorded and written to the world state, under the placing cell, even if that cell is no longer
loaded. The transform is in world space, so the next build of the placing cell draws the reference
at its resting pose without changing its plugin cell. A body still moving when its cell unloads
keeps its last resting pose, not a pose in the air. A crate should not be found in mid-air after a
reload.

This write rebuilds no cell. The body already draws at its resting pose through its
[draw delta](dynamic-body-drawing.md), so a rebuild would draw the same frame. A body that
falls asleep exactly where its build placed it writes nothing, because there is nothing to save. A
loaded room full of clutter at rest therefore causes no rebuild at all.

## Performance

A step is a few hundred microseconds of tight `simd` math, which is exactly what Swift's `-Onone`
handles worst: it runs about 24 times slower unoptimized. So the 2 ms step budget is checked by
`make test PLAN=Perf`, which builds with optimization. It keeps the Debug configuration, because
`@testable import` needs `ENABLE_TESTABILITY`, and uses its own derived data folder. A normal
`make test PLAN=RealData` checks the step against a loose limit, to catch a large regression
([testing](../testing.md)).
