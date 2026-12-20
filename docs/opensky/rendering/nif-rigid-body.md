---
type: Subsystem
title: NIF rigid bodies and constraints in OpenSky
description: How OpenSky reads bhkRigidBodyCInfo2010 bodies and bhk constraints from NIF
  files, converts their units, and decides which bodies are simulated.
tags: [format, nif, havok, physics, ragdoll, constraints]
---

# NIF rigid bodies and constraints in OpenSky

The layouts and the vanilla data are on [the Skyrim page](../../skyrim/formats/nif-rigid-body.md).
This page covers how OpenSky reads them.

## Rigid body values

OpenSky does not read the `550_660` and `2014` versions of the rigid body info. It does not
read the auto remove level, response modifier flags, shape keys, and force collided bytes.

Units:

- Positions (center of mass, and every joint pivot) are converted with the `69.99125`
  factor, like collision. Pivots, lengths, and prismatic distances are converted the same way.
- Mass (kg), inertia (kg m^2), velocity limits (m/s and rad/s), and damping (fraction per
  second) stay in SI units. The physics step chooses its own units, and a half-converted
  body is worse than an unconverted one.
- OpenSky transposes the inertia tensor, so it works on column
  vectors like every other rotation.

OpenSky keeps the four enum bytes raw as well as named, so a modded value is not lost.

## A body is simulated when it has mass

OpenSky treats a body as simulated only when it has a known simulated motion system and a
positive, finite mass.

## Constraints

OpenSky keeps each joint once, and maps each end back to the name of its target node.

The older Oblivion orders in `nif.xml` are not read.

An unknown motor type is an error, because the rest of the block cannot be read.

The repeated constraint info inside `bhkMalleableConstraint` is skipped. The outer block
already names the two bodies, and a second copy that disagrees would give two answers.
The repeated constraint info inside `bhkBreakableConstraint` is skipped too.

A joint that fails to decode loses only that joint. The body and its other joints are
kept, because a ragdoll with one missing limb is better than none. A constraint class that
OpenSky does not read is counted as unsupported.

OpenSky keeps the inner joint of a `bhkBreakableConstraint` with the threshold. A ragdoll
uses the inner joint.
