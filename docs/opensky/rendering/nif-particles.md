---
type: Subsystem
title: NIF particle systems in OpenSky
description: How OpenSky reads particle blocks from NIF files and builds a particle system
  from the scene graph.
tags: [format, mesh, particles, io]
---

# NIF particle systems in OpenSky

The block layouts and the vanilla data are on
[the Skyrim page](../../skyrim/formats/nif-particles.md). See
[particle playback](particles.md) for the simulation.

## NiParticleSystem and BSStripParticleSystem

OpenSky uses the Shader Property and Alpha Property refs, and the Data ref (`NiGeometry` Data
on stream 83, `NiParticleSystem` Data on stream 100). It does not use the bounding sphere, the
skin, the skin instance, or the material data.

## Modifiers and emitters

OpenSky reads these blocks:

- Emitters: `NiPSysBoxEmitter` (width, height, depth), `NiPSysCylinderEmitter` (radius,
  height), `NiPSysSphereEmitter` (radius), `NiPSysMeshEmitter` (see below).
- Modifiers with values: `BSWindModifier` (strength), `BSPSysScaleModifier` (scale list),
  `BSPSysLODModifier` (begin and end distance, end emit scale, end size).
- `NiPSysPositionModifier` moves each particle by its velocity, which the simulation always does.
- Age death, spawn, gravity, rotation, bound update, drag, inherit velocity, and sub-texture:
  see [Parameter modifiers](#parameter-modifiers).

### NiPSysMeshEmitter

OpenSky reads the positions, normals and triangles of each `BSTriShape`,
`BSSubIndexTriShape` or `BSDynamicTriShape` the refs name. It moves them into the particle
system's space with the shape's scene graph transform. A skinned shape uses its bind pose.
At most 65,536 vertices are kept per emitter.

## Emitter controllers

OpenSky reads each `NiPSysEmitterCtlr` and `BSPSysMultiTargetEmitterCtlr` as the Skyrim page
describes, and the other particle controllers as in [Parameter controllers](#parameter-controllers).
It reads `BSPSysMultiTargetEmitterCtlr` like `NiPSysEmitterCtlr` and
ignores the two extra fields.

## Controller manager sequences

OpenSky decodes the controllers once for the default pick and once for each sequence that
feeds the system, so the graph can switch between them
([particle playback](particles.md#sequences)).

## Parameter modifiers

What OpenSky does with them. nif.xml names the fields but not their exact effect, so the
items marked "inferred" are OpenSky's reading, not confirmed against the game:

- Gravity. A planar pull adds `axis * strength` to the velocity each second. A spherical
  pull points at the gravity object and fades by `exp(-decay * distance)` (inferred). The
  axis turns with the gravity object unless the modifier is world aligned. Turbulence adds a
  random push of up to `turbulence * turbulenceScale` per second on each axis (inferred).
- Drag. A particle within `range` of the drag object, measured along the axis, loses
  `percentage` of its speed each 1/30 second (inferred). Past the range the drag fades to
  none over `rangeFalloff`.
- Rotation. Each particle starts at the angle plus or minus its variation, and spins at the
  speed plus or minus its variation. With random speed sign, half spin the other way. Each
  update adds the time step times the speed to the angle. An angle above 10 pi starts again
  at 0; otherwise one whole turn comes off an angle above 2 pi. A negative angle is not
  wrapped (behaviour observed in the game). A
  billboard turns in the screen plane, because it has one free turn. A mesh particle spins
  about the axis, or about its own random axis when random axis is set.
- Sub-texture. A particle picks its start frame, loop start frame, and frame count, each
  plus up to its fudge at random (inferred). It plays the frame count over its life. Past
  the end frame it goes back to the loop start frame. The frames index the subtexture
  offsets of `NiPSysData`.
- Inherit velocity. A new particle in a world-space system takes, with the given chance in
  percent, the inherit object's velocity times the multiplier plus or minus the variation.
  The object is a node; when a controller or graph moves it, such as a weapon tip, its own
  speed counts. Without an object, the system's velocity is used.
- Age death and spawn. A particle dies at the end of its life. With spawn on death set, it
  first spawns children that start at its place and speed. A particle spawns while its
  generation is at most the generation count, so a count of 0 spawns once (inferred).
- Bound update. The skip count is read and shown in the mesh preview.
- `NiPSysGravityStrengthCtlr` sets the gravity strength, and `NiPSysInitialRotSpeedCtlr`
  sets the rotation speed of new particles.

## Parameter controllers

A system with no controller chain at all steps anyway, so synthetic test meshes keep working.

## Force modifiers

Each object Ptr names a node; OpenSky places the bomb or collider at that node's origin in
the system's space, and the simulation moves it to the world with the system. Semantics:

- Bomb: a push of `delta V` per second away from the bomb (negative pulls). Spherical
  pushes away from the point, cylindrical away from the axis line, planar along the axis
  on each side. The push fades with no decay (1), linear decay (`1 - d / decay`), or
  exponential decay (`exp(-d / decay)`).
- Collider: a particle that crosses the plane rectangle, or enters the sphere, either dies
  or stops at the surface. Its speed into the surface turns back, times the bounce factor.
- Recycle bound: a particle that leaves the box comes back in on the other side, so a
  system that follows the camera keeps the view filled. OpenSky reads the offset as the
  box's lowest corner and the extent as its full size, measured from the bound object.
  Vanilla stores offset (-391, -250, 0) with extent (782, 500, 695), which fits that
  reading, but it is not confirmed in the game.

## Mesh particles

OpenSky draws the pool's meshes at each particle of an
effect ([particles](particles.md#mesh-particles)).

## Not read

- Skin and material data. Particles do not need them.
- Shader properties other than `BSEffectShaderProperty`. For example, a lit particle
  system that uses `BSLightingShaderProperty` gets its material from the mesh material path.
- An unknown modifier type is marked unsupported and skipped. Vanilla has none. Broken
  bytes inside a known block are an error, and the caller skips the file.

## From scene graph to particle system

OpenSky walks the scene graph from the footer roots. It adds up the `NiNode` transforms, stops
at depth 64, and stops on loops. Like the mesh walk (see
[NIF](nif.md)), it drops an `EditorMarker` subtree and a hidden subtree, and it
enters only the active child of a `NiSwitchNode`. A hidden object keeps its systems when
something can show it later: a `NiVisController` on it, a sequence with a visibility track
for its name, or an `hkVis:` extra data value for its name. A lightning bolt follows the same
rule. Each `NiParticleSystem`,
`BSStripParticleSystem`, or `NiMeshParticleSystem` becomes one particle system with its world
transform, capacity, emitters, modifiers, effect shader, and alpha property, and the names
of the nodes above it.

All vanilla effect NIFs checked (109 files, 216 systems) decode without errors. In
Whiterun, every particle system has an effect shader and an alpha property.
