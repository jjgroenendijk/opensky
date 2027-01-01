---
type: Subsystem
title: Ragdoll joint solver
description: How a skeleton NIF becomes a ragdoll, what the Havok constraint angles are read as, why the joint solver uses sequential impulses, which bones collide with each other, how a ragdoll comes to rest, and how script constraints hold ragdolls and loose bodies.
tags: [engine, physics, havok, ragdoll, nif]
---

# Ragdoll joint solver

The skeleton data the solver reads is on [the Skyrim page](../../skyrim/physics/ragdoll-solver.md).

This page covers the physics of a ragdoll. Death, the hand-off from animation, and saving are on
the [death and ragdoll](ragdoll.md) page. The joints run inside the same fixed step as
[dynamic rigid bodies](dynamic-bodies.md). A step that receives joints treats its bodies
as one ragdoll.

## Building a ragdoll

The ragdoll is built from these:

- Each body that can be simulated becomes one dynamic body, matched to an animation bone by

- Each constraint becomes one joint. Both pivots and axes move from the entity's own space,
  through the body's transform, into the body's center-of-mass frame. That is the frame every
  impulse is measured in.
- Each bone keeps its bind pose matrix: where the skeleton draws it with no animation. Then
  `animatedBoneMatrix * bindInverse` is the rigid move from the bind pose to the animated pose.
  The hand-off uses this product, and writing a bone back uses its inverse.

Nothing is dropped silently. A body whose target is not a bone, a body with no mass, a joint
whose end is not in the set, and a constraint class with no limit model are all listed as
skipped. The vanilla humanoid skips nothing: 18 bones and 17 joints.

## Reading the constraint angles

These readings are stated, not assumed:

| Field | Read as | Confidence |
| --- | --- | --- |
| `coneMaxAngle` | Largest angle between the two bodies' twist axes | Firm. That is what a cone limit means |
| `planeMinAngle`, `planeMaxAngle` | Signed limit on the twist axis leaving body A's plane | Could mean something else |
| `twistMinAngle`, `twistMaxAngle` | Limit on the roll around the shared twist axis | Firm |
| `minAngle`, `maxAngle` (hinge) | Limit on the hinge's rotation, measured like twist | Firm |
| `maxFriction` | A rate: the part of the joint's relative spin removed per second | A modelling choice |

OpenSky reads `maxFriction` as a rate. This
is safe: friction only removes energy, so a wrong scale makes a corpse stiff or floppy, but never
unstable.

## The solver

The solver uses sequential impulses. Each substep visits each joint a fixed number of times. A
visit computes the joint's current error, solves for the impulse that removes the rate of that
error, and applies it to both bodies. Drift that is left over is then removed from the positions
and orientations, not from the velocities.

The rejected option was position-based dynamics (XPBD). It moves positions onto the constraints
directly and reads velocities back from the move. It handles stiff chains well with few
iterations, which is a real advantage for an 18-bone ragdoll. It lost on one point: the contact
solver already uses sequential impulses with position recovery for penetration. A ragdoll bone
touches the floor and is jointed to its neighbor in the same substep. Two solver families on one
body's velocities undo part of each other's work every iteration. Using the contact solver's
family makes the two passes work together, with one set of tuning constants.

Four rules keep it bounded. Each one came from a measurement:

- No restoring bias on a limit. A first version pushed the error's rate to a negative multiple of
  the error (the textbook Baumgarte term), so a violated limit recovered through velocity. The
  contact solver already refuses this for penetration. The velocity it writes is energy the joint
  invents: a vanilla humanoid sped up from 20 to 52 units a second over 30 seconds, and one ankle
  limit's error grew from 0.27 to 1.77 radians. Moving recovery into the position step fixed it.
- Position corrections add up, and are applied once. They take several passes over the joints,
  because a correction moves one link per pass and a humanoid is six links from pelvis to hand.
  With one pass the knees stayed seven units apart. But applying each pass separately spends the
  whole correction budget several times in one substep. That is a teleport, and a teleport does
  work against gravity. So: add up, clamp once, apply once.
- Contacts and joints are one velocity solve. Normal clutter still uses four contact iterations. A
  ragdoll uses sixteen combined iterations, and swaps whether contacts or joints go first each time.
  Their impulses are kept for the whole substep, so the floor and the chain converge together. The
  contact impulses and the pivot impulses of the joints also carry over to the next substep, at nine
  tenths. From zero, sixteen iterations cannot hold a chain of bones against gravity: each bone of a
  corpse on the floor sank at 10 to 20 units a second, and the position recovery that lifted it
  again made the corpse creep. Position recovery fixes joint drift first and floor penetration last,
  so it cannot cause the next substep's contact.
- Every impulse is checked to be finite, and every effective mass is checked for size before any
  division. A degenerate joint adds nothing instead of a NaN.

Joints are visited in list order, for a fixed number of iterations, with no early exit except on
the joint's own numbers. So two identical runs give bit-identical poses.

## Self-collision

A ragdoll's bones collide with each other only in the pairs the skeleton's own Havok biped
filter allows.

With every pair on, a corpse lying still carried 30 to
45 contacts and shook forever. With every pair off, a limb can pass through the torso.

### Which pairs collide

Havok does not publish its biped pair table, so this rule is OpenSky's. A pair collides when all
four hold:

1. Both bodies have a part number. A body on another layer says nothing about biped collision.
2. Neither has `No Collision`.
3. The part numbers differ. Two bodies with one part are the same body part modelled twice.
   Vanilla does this: `NPC COM` and `NPC Spine` are both `P_BODY`, and they are the second
   deepest overlap.
4. The bodies are more than two joints apart in the ragdoll's joint graph. One joint holds two
   capsules together at a pivot, so they overlap there. Two joints is a pair held by a shared
   parent: the two thighs at the pelvis, upper arm and spine at the shoulder.

Rule 4 uses graph distance, not an anatomy table. It comes from the same file as the bodies, so a
skeleton that is not a biped (a dragon, a spider, a mod creature) works without anyone writing
down its anatomy.

On the vanilla humanoid, 116 of 153 pairs collide, and none of the 24 that overlap at the bind
pose are among them. So the arms cannot pass through the torso, and the solver never sees the
standing contacts.

The limit: a pair collides as whole capsules. A limb can still pass through a bone two joints
away, which on a humanoid is a forearm through its own shoulder. Ragdolls also do not collide
with each other.

## Coming to rest

A ragdoll rests by the same rule as clutter ([rest](dynamic-bodies.md#rest)). Its joints make it one
island, so all bones rest in the same step.

The bones keep their pose at rest. The one exception is a joint that a self-collision contact holds
open by more than 2 units, or turned more than 0.06 radians outside its limits. Then a position-only
joint projection runs until every joint is inside half of those numbers. It gives no velocity. It does
not run for smaller gaps, because closing them all along a leg moves the foot by several units.

A sleeping ragdoll is not solved at all. So a settled corpse costs nothing and keeps its pose. An
impulse wakes it like any other dynamic body.

## Script links

OpenSky solves each one as a point joint, with the same solver as the joints
inside a ragdoll, once each physics step after the bodies move.

- A link joins two bone bodies of two ragdolls, or of one.
- A pin holds a ragdoll bone, or a loose body such as a hanging key, at a world point. In the
  solve, the point is a body too heavy to push. The ragdoll's own joints are solved with it, so
  the whole body follows the pinned bone.
- A carrier moves a pin by adding it again each frame, as a dragon does with its prey. The heavy
  body then has the speed of the point. Without that speed the pin would stop the bone in each
  step, and a dragon would leave its prey on the ground.
- A link joins two loose bodies, such as a key and a chain a mod hangs from it. Both wake.
- A link joins a loose body to a ragdoll bone, such as a lantern a mod hangs from a corpse's
  hand. The loose bodies and the ragdolls step in two worlds, so this link is solved after both
  have stepped in a frame, once per fixed step the frame covers.

Each offset is in its body's own space, in engine units. The CK wiki does not give the unit.
A sleeping loose body is not held, so it stays where it rests.
