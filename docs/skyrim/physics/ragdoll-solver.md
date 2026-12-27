---
type: Game Behaviour
title: Ragdoll skeleton data
description: What a skeleton NIF holds for a ragdoll, what the measured Havok constraint data shows, which filter bits it carries, and how script constraints work.
tags: [engine, physics, havok, ragdoll, nif]
---

# Ragdoll skeleton data

## Building a ragdoll

A skeleton NIF has no ragdoll container class. It has `bhkRigidBody` blocks, each under a
`bhkBlendCollisionObject` that targets a named `NiNode`, and constraint blocks that join pairs of
them ([NIF rigid bodies](../formats/nif-rigid-body.md)). The `NiNode` name is spelled exactly like
the `hkaSkeleton` bone, for example `NPC L Calf [LClf]`.

The game puts the NIF body of each bone in the place of the body in `skeleton.hkx`, and takes the
joints from the NIF too. The two files differ: the human linear damping is 0.1 in the NIF and 0 in the
other. If one body has no partner of its name, the physics has no link to the graph.

A step is 1/60 s, with at most 3 in a frame. The solver makes 4 iterations, with tau 0.6 and
damping 1. The human bodies have linear damping 0.1 and angular damping 0.05, and the head 0.25.
How they stop is on [how bodies come to rest](rest.md).

## Reading the constraint angles

`bhkRagdollConstraint` stores five angles and `bhkLimitedHingeConstraint` two. Havok does not
publish what it does with them.

Two readings were settled by measuring the vanilla humanoid at its bind pose.

The roll direction: the angle runs from body B's reference axis to body A's. In that direction,
all four hinge kinds in the skeleton sit inside their ranges: knee -0.054 in `[-1.920, 0]`,
ankle -0.498 in `[-0.596, 0.063]`, elbow +0.019 in `[0, 1.920]`, wrist -0.060 in
`[-0.087, 0.349]`. The other direction puts three of the four outside, the ankle by 0.44
radians. A standing skeleton would then fight its own ankle limit before anything moved. The
vanilla cones all have symmetric twist ranges, so they cannot tell the directions apart. They
follow the hinges.

The unit of `maxFriction`: the humanoid has only two values across 17 joints, 10.0 on every cone
and 0.01 on every hinge. That is too little to find a unit from.

The bind pose is otherwise very nearly satisfied, which shows the frame mapping is right. Every
cone and plane angle is under 0.08 radians. The pivots match exactly on 14 of the 17 joints. The
other three have built-in slack, the same on left and right: knees 4.3 units, elbows 2.6, neck
1.4. That is in the data, not a decode error.

## Self-collision

A vanilla humanoid is 18 capsules with radii up to 18 units, on bones about 20 units long. So
neighbors overlap heavily by design: at the joints, but also left thigh against right thigh at
the pelvis, and upper arm against spine at the shoulder. At the bind pose, 24 of the 153 pairs
already overlap, the deepest by 12 units.

### What the file says

nif.xml's `CollisionFilterFlags` is a bit field over the one flags byte of `HavokFilter`: bits 0
to 4 are a `BipedPart`, bit 5 is `MOPP Scaled`, bit 6 is `No Collision`, bit 7 is
`Linked Group`. The part number is meaningful "only if the Layer is 8 (or 32/33 for Skyrim and
later)": `SKYL_BIPED`, `SKYL_DEADBIP`, `SKYL_BIPED_NO_CC`
([nif.xml](https://github.com/niftools/nifxml/blob/develop/nif.xml)).

The vanilla humanoid confirms this. All 18 bodies are on layer 8, in group 0, with no
`No Collision` bit, and both copies of the filter agree. Every part number matches the right
`BipedPart` name:

| Bone | Part | Bone | Part |
| --- | --- | --- | --- |
| `NPC Neck` | 0 `P_OTHER` | `NPC L Thigh` | 8 `P_L_THIGH` |
| `NPC Head` | 1 `P_HEAD` | `NPC L Calf` | 9 `P_L_CALF` |
| `NPC COM` | 2 `P_BODY` | `NPC L Foot` | 10 `P_L_FOOT` |
| `NPC Spine` | 2 `P_BODY` | `NPC R UpperArm` | 11 `P_R_UPPER_ARM` |
| `NPC Spine1` | 3 `P_SPINE1` | `NPC R Forearm` | 12 `P_R_FOREARM` |
| `NPC Spine2` | 4 `P_SPINE2` | `NPC R Hand` | 13 `P_R_HAND` |
| `NPC L UpperArm` | 5 `P_L_UPPER_ARM` | `NPC R Thigh` | 14 `P_R_THIGH` |
| `NPC L Forearm` | 6 `P_L_FOREARM` | `NPC R Calf` | 15 `P_R_CALF` |
| `NPC L Hand` | 7 `P_L_HAND` | `NPC R Foot` | 16 `P_R_FOOT` |

A mask read at the wrong width or offset could not match the anatomy like this by chance.

## Script links

`Game.AddHavokBallAndSocketConstraint` holds a pivot on one body to a pivot on another, with
rotation free. A pin's point is the other reference's node and offset when the constraint is made,
such as the rope's `JointHelper01` in `HangedManScript`. No vanilla script asks for a link between
two loose bodies, or a loose body and a ragdoll bone; a mod can. A ragdoll that stops simulating
drops its links and pins, as the wiki says a constraint breaks when the actor gets up.
