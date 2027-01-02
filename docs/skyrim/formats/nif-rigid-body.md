---
type: File Format
title: NIF rigid bodies and constraints
description: Skyrim SE bhkRigidBodyCInfo2010 dynamics, bhk constraint layouts, ragdoll
  carriers, and what the vanilla data shows about them.
tags: [format, nif, havok, physics, ragdoll, constraints]
---

# NIF rigid bodies and constraints

A `bhkRigidBody` holds the physics values of a body (mass, damping, friction) and links to
its joints (constraints). This page covers those values and the joint layouts. The
collision object, filters, and shapes are in [NIF Havok collision](nif-collision.md).
See [dynamic rigid bodies](../physics/dynamic-bodies.md) and [ragdoll](../physics/ragdoll.md) for
how they are simulated.

Source: NifTools [`nif.xml`](https://github.com/niftools/nifxml/blob/develop/nif.xml),
`bhkRigidBodyCInfo2010`, `bhkConstraint`, and the constraint info structs.

## Rigid body values

Skyrim uses `bhkRigidBodyCInfo2010`. The `550_660` and `2014` versions are for older games
and Fallout 4. After the response and callback bytes, in
order, little-endian:

| Field | Bytes | Notes |
| --- | --- | --- |
| Translation, rotation | 16 + 16 | `Vector4` and `hkQuaternion`. Used only by `bhkRigidBodyT` |
| Linear, angular velocity | 16 + 16 | `Vector4`, W unused |
| Inertia tensor | 48 | `hkMatrix3`: three rows of four floats, the fourth unused |
| Center of mass | 16 | `Vector4`, W unused |
| Mass, linear damping, angular damping | 4 each | |
| Time factor, gravity factor | 4 each | |
| Friction, rolling friction multiplier, restitution | 4 each | |
| Max linear velocity, max angular velocity, penetration depth | 4 each | |
| Motion system, deactivator, solver deactivation, quality | 1 each | `hkMotionType`, `hkDeactivatorType`, `hkSolverDeactivation`, `hkQualityType` |
| Auto remove level, response modifier flags, shape keys, force collided | 1 each | |
| Unused | 12 | |
| Constraint count and refs | 4 + 4 each | Count at most 256, and must fit the block |
| Body flags | 2 | uint16 for BS stream 76 and later. Bit 1: responds to wind |

Units:

- Mass is in kg, inertia in kg m^2, velocity limits in m/s and rad/s, and damping is a
  fraction per second.
- The inertia tensor is stored by rows.
- The game lowers a maximum linear speed above 100 m/s to 100.
- The deactivator byte says whether the body may come to rest: 1 is yes, 0 is no. The names in
  `nif.xml` say otherwise. The solver deactivation byte picks the brake on a slow body
  ([how bodies come to rest](../physics/rest.md)).

## A body is simulated when it has mass

The game reads the motion system byte as a plain number. The names in `nif.xml` are shifted against
it:

| Number | Meaning in the game | Name in `nif.xml` |
| --- | --- | --- |
| 1 | Dynamic | `MO_SYS_DYNAMIC` |
| 2 | Sphere inertia, moves | `MO_SYS_SPHERE_INERTIA` |
| 3 | Box inertia, moves | `MO_SYS_SPHERE_STABILIZED` |
| 4 | Keyframed | `MO_SYS_BOX_INERTIA` |
| 5 | Fixed | `MO_SYS_BOX_STABILIZED` |
| 6 | Thin box, moves | `MO_SYS_KEYFRAMED` |
| 7 | Character: moves with its mass | `MO_SYS_FIXED` |
| 0, 8, 9, any other | Fixed, with no movable mass. A script cannot make it dynamic later | |

The game's own "does this body move" test counts only 1, 2, 3, and 6, so it does not count 7. Number
1 picks sphere inertia when the smallest inertia is more than 0.8 of the largest, else box inertia.

Only numbers 2 to 5 appear in vanilla. Every exterior body and about 1,000 clutter bodies say 5 with
`MO_QUAL_INVALID` and mass 0, so they say "fixed".

Masses are sensible. Clutter runs from 0.1 to 700 kg, and skeleton bodies from 0.2 to 750
kg. Both peak between 1 and 10 kg. This shows the values are read at the right offset.

## Fixed, keyframed, or moving

A fixed body never moves. A keyframed body moves only when an animation or a script moves it. The
game decides this in steps.

1. The number in the file, as in the table above.
2. A body with mass 0 is corrected by its layer. On layer 2 (animated static) and 28 (small
   transparent animated) the number stays. On layer 14 (trap) and 29 (ward) it becomes keyframed. On
   every other layer it becomes fixed. A body with a mass keeps its number: 4 stays keyframed and 5
   stays fixed. A keyframed body keeps its mass, so a script can make it dynamic later. A body with
   a mass and an invalid quality gets the quality "moving".
3. The base object of the reference, when its 3D is attached. For a `STAT` or `SCOL` whose mesh
   root has the Havok bit (`BSXFlags` 0x2), all bodies become fixed, whatever their mass or number.
   Other bases keep the result of step 2.

A script can change the motion type later, but a body with mass 0 changes only between keyframed and
fixed. A reference attached to another object becomes keyframed. The bodies on a living actor are
keyframed, beside its movement capsule.

Example: a door leaf with mass 0 on layer 2 and number 4 is keyframed, and its frame on layer 1 is
fixed.

## Constraints

A body lists refs to the joints it is part of. A joint links two bodies, and both list it,
so the same block appears twice in a model.

Every constraint starts with `bhkConstraintCInfo`: an entity count (always 2), two entity
pointers, and a priority. Then comes the data for the type, in the Fallout 3 and later order
(`since="20.2.0.7"`), which Skyrim uses.

| Block | Data |
| --- | --- |
| `bhkBallAndSocketConstraint` | Pivot A, pivot B |
| `bhkStiffSpringConstraint` | Pivot A, pivot B, length |
| `bhkHingeConstraint` | Per body: axis, two perpendicular axes, pivot |
| `bhkLimitedHingeConstraint` | The same two frames, then min angle, max angle, max friction, motor |
| `bhkPrismaticConstraint` | Per body: sliding axis, rotation axis, plane normal, pivot; then min distance, max distance, friction, motor |
| `bhkRagdollConstraint` | Per body: twist axis, plane normal, motor axis, pivot; then cone max, plane min and max, twist min and max, max friction, motor |
| `bhkMalleableConstraint` | Inner constraint type, a repeated constraint info, the inner data, strength |

Every frame vector is a `Vector4` with an unused W. Axes have no unit. Pivots, lengths, and
prismatic distances are positions. Angles are radians. A ragdoll cone has
no stored minimum; `nif.xml` says it is minus the maximum.

The motor (`bhkConstraintMotorCInfo`) starts with a type byte:

| Type | Data |
| --- | --- |
| 0 | Nothing |
| Position | 6 floats and an enabled flag |
| Velocity | 4 floats and two flags |
| Spring damper | 4 floats and a flag |

`bhkBreakableConstraint` wraps another joint: after its constraint info come the inner type
(uint32), a repeated constraint info (16 bytes), the inner data, a float32 break
threshold, and a uint8 "remove when broken" flag.

Each solve, the game takes the impulse of every row of the joint, pulls and turns alike, and
compares the root of the sum of their squares with the threshold, in Havok impulse units. A greater
value breaks the joint in that step. Impulses of earlier steps do not add up, and there is no
chance. Example: rows of 3, 4, and 12 give 13, so a threshold of 12.5 breaks.

| "Remove when broken" | After the break |
| --- | --- |
| Set | The joint is off at once and leaves the world at the next solve |
| Not set | The joint stays in the world but does nothing, and nothing switches it on again |

A break is not saved and does not last through a cell unload. The model is built again from the
file, so the joint is whole again.

The impulse of the solve that breaks the joint still acts. The threshold is 10 when a joint gives
none. A break makes no sound, sends no script event, and wakes no body: a joint is solved only while
its bodies are awake. Afterwards each body rests by the normal rule.

`bhkBallSocketConstraintChain` joins a list of bodies with one ball-and-socket joint per
link: a uint32 pivot count, that many `Vector4` pivots (two per link), float32 tau,
damping, constraint force mixing, and maximum error distance, a Ref list of the chained
entities, then a constraint info (16 bytes) that repeats the first two entities. Link `i`
joins entity `i` and entity `i + 1`.

Both classes are in vanilla meshes. On the install, 8 breakable joints are in meshes such
as `critters\bee\critterbeehive.nif` and `traps\boards\breakableboard01.nif`, and 6 chains
in traps such as `traps\macetrap\trapmace01.nif` and
`traps\bonealarm01\trapbonealarmhavok01.nif`.

## Ragdolls

A Skyrim skeleton NIF has no ragdoll container. Each bone's body hangs on a
`bhkBlendCollisionObject`, and the bone is the name of the `NiNode` the object targets. In
vanilla, 1,193 of 1,196 skeleton bodies use `bhkBlendCollisionObject`, and all 1,136
skeleton joints name a bone at both ends.

Only two constraint classes hold the vanilla ragdolls: 624 `bhkRagdollConstraint` and 512
`bhkLimitedHingeConstraint`. The pairs make anatomical sense. `Bip01 L Calf -> Bip01 L
Thigh` and `Bip01 L Forearm -> Bip01 L UpperArm` are limited hinges. Shoulders and hips are
ragdoll cones. Clutter adds 141 limited hinges, 3 hinges, and 2 ragdolls on hanging props.
`bhkBallAndSocketConstraint`, `bhkStiffSpringConstraint`, `bhkPrismaticConstraint`, and
`bhkMalleableConstraint` do not appear in vanilla.

## Vanilla data

Six Tamriel cells around (6, -2), every mesh under `meshes\clutter\`, and every actor
skeleton:

| Group | Models | Bodies | Simulated | Joints |
| --- | --- | --- | --- | --- |
| Exterior cell models | 54 | 44 | 0 | 0 |
| Clutter meshes | 1746 | 1781 | 754 | 146 |
| Actor skeletons | 72 | 1196 | 1193 | 1136 |
