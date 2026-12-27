---
type: Subsystem
title: Particle playback
description: CPU particle simulation from NIF particle systems, camera-facing billboards, blend families mapped from NIF alpha functions, wind input, and the
  Particles controls.
tags: [rendering, particles, metal, weather]
---

# Particle playback

The game's rules are on [the Skyrim page](../../skyrim/rendering/particles.md).

NIF particle definitions become CPU simulations owned by the cell, drawn with one instanced call per
system. Decoding is on the [NIF particle systems](nif-particles.md) page. The meaning of
emitters, modifiers, and `AlphaFunction` values comes from NifTools
[`nif.xml`](https://github.com/niftools/nifxml/blob/develop/nif.xml). The runtime policies below are
OpenSky choices, not known Creation Engine constants.

## Lifetime

Particle definitions are cached, unchanged, beside each loaded model. Every placed reference gets
fresh playback state, seeded by its form ID and the system index. The render scene owns the
playbacks while its cell is loaded, and the instance buffers and effect textures are part of the
scene's residency. Unloading the cell frees them.

A change in a cell builds the whole cell again, and with it new playbacks. When the renderer takes
the new scene, each new playback goes on from the old one of the same reference and system: its
particles, its clock, and its sequences. So a fire keeps burning while something else in its cell
changes. A system that the old scene did not have starts empty.

Each playback owns a shared buffer with three ranges, one per frame in flight. Its capacity is the
`NiPSysData` `BS Max Vertices`, clamped to 2,048 per system.

## Simulation

The simulation is deterministic for a seed and a sequence of steps. Where and when a particle starts
follows [the game's rules](../../skyrim/rendering/particle-motion.md#birth-rate).

- A mesh emitter picks a point and a direction on its shapes by
  [the game's rules](../../skyrim/rendering/particle-motion.md#start-place). Its geometry comes from
  the drawing data of the shapes.
- Active modifiers run in file order. Gravity, drag, and wind follow
  [the game's rules](../../skyrim/rendering/particle-motion.md). Scale follows the decoded size
  curve. Modifiers that are not supported do nothing and show up in the parser's diagnostics.
- Subtexture offsets pick each particle's rectangle in the texture atlas. A sub-texture
  modifier sets the start frame, the loop start, and the frame count, so a particle plays its
  atlas frames.
- A rotation modifier sets each particle's start angle and spin speed, with their variations.
- An inherit velocity modifier adds a share of the emitter's velocity to a new particle in a
  world-space system.
- A particle collider makes a particle bounce, or removes it when it dies on
  collision, where its path first meets a collider.

The game's limit of 15 births counts for one frame. A far system steps less often
([update bands](../core/update-bands.md)), so its limit grows with the 1/60 s frames that the step
covers. The user's emission scale and the share of a master system multiply the births like the
particle budget.

A controller that a controller manager drives takes its keys and timing from one sequence.
Until something plays a sequence, OpenSky plays one default sequence per controller, chosen
among the sequences that feed it: the first whose name ends in `idle` (any case), else the
first loop, else the first. This is an OpenSky policy, not a value read from the game. A
controller with no keys in that sequence keeps its own keys.

## Sequences

An effect model's behaviour graph plays a NIF sequence with a `BGSGamebryoSequenceGenerator`
([effect graphs](../animation/effect-graphs.md)). The hand effects of spells, for example, run
`Magic\CastingBasic.hkx`, whose states play `mIntro`, `mCharge`, `mReady`, and `mCast`. The
graph moves between these states on the actor's animation events, such as
`MLh_SpellFire_Event`.

Each particle system keeps its controllers as every sequence feeds them. When the graph plays a
sequence that feeds the system, the system switches to those keys and timing and starts them
from 0. The living particles stay. A controller the sequence does not feed keeps its
default-sequence keys. A sequence that feeds none of the system's controllers changes nothing.

An offscreen render at an exact time resets to the seed and steps in 50 ms slices, so frame tests
repeat.

## Drawing

The CPU uploads the center, radius, color, and texture rectangle of each live particle, with
[the camera fade](../../skyrim/rendering/particles.md#size-and-camera-fade) in the alpha. The vertex
shader builds six corners around each center from the camera's right and up vectors, so there is no
vertex or index buffer. Particles test depth against opaque geometry and never write depth. A
system is not drawn when [the bound](../../skyrim/rendering/particles.md#the-bound) of its live
particles lies outside the view. Its simulation still runs, so it looks the same when it comes back
into view.

The fragment shader shades a particle like an effect shape that faces the eye ([effect
shapes](nif-materials.md#effect-shapes)): the system's base color, palette, soft effect, effect
lighting, and point lights. Textures arrive as linear values, so the shader first takes them back
to the stored values the game multiplies ([the
colour](../../skyrim/rendering/effect-shapes.md#the-colour)). The particle color is the vertex
color and alpha. An effect shader takes it only when its `Vertex_Colors` flag (SLSF2 bit 5) is on:

| `Vertex_Colors` | `Vertex_Alpha` | A particle's own color and alpha |
| --- | --- | --- |
| on | on or off | Both apply |
| off | on or off | Both are dropped: the particle keeps the shader's color at full alpha |

The `Vertex_Alpha` flag (SLSF1 bit 3) changes nothing for an effect shader, on a particle
system or on a plain shape. A strip particle system always takes its color and alpha. So the
1292 vanilla soft effect shaders on particle systems that set vertex colors without vertex
alpha still fade. A playback takes its reference's `XEMI`
emittance for external emittance. Fog takes the light away from an additive system instead of mixing
in the fog color, because the sum already shows the fogged scene behind it.

| NIF source and destination | Pipeline | Used for |
| --- | --- | --- |
| `SRC_ALPHA`, `ONE` (6 and 0), and the pairs [the game draws as it](../../skyrim/formats/nif-materials.md#nialphaproperty) | Additive | Flame, sparks, glow |
| 4 and 1, 1 and 2, 4 and 7 | Multiply; the shader applies the fog and the alpha of each pair | Modulation effects |
| Anything else, or none | Alpha | Smoke, steam, water |

The game blends particles on stored gamma-space values in a float target, like other
translucent meshes ([blending](image-space.md#blending)). The effect shader then does three
more things:

- An alpha test discards a pixel whose final alpha is below the draw's alpha reference.
- A soft particle reads the scene depth and multiplies alpha by
  `saturate((scene depth - particle depth) / soft depth)`. A pixel whose faded alpha is below
  0.003 is discarded.
- Falloff is worked out per vertex, so it needs vertex normals. A shape without normals uses a
  falloff of 1. OpenSky gives particles a falloff of 1.

Placed and effect systems draw far to near, by the distance from the camera to the emitter
origin. Inside an alpha or multiply system, the particles also draw far to near. Additive
systems are not sorted inside, because a sum does not depend on order. Rain and snow are not
particle systems: they draw last, through the same pipelines ([precipitation](../sky/precipitation.md)).

## Ribbons

Some systems draw bands instead of squares. A band joins two points. The bands use the same effect
shading, blend pipelines, and depth rules as the squares, and the same instance layout.

| System | Bands |
| --- | --- |
| `BSStripParticleSystem` | Two crossed ribbons along the trail of each particle |
| [Lightning](#lightning) | Two crossed ribbons along each bolt |
| Rain | Each drop as a streak along its velocity, in one texture cell ([precipitation](../sky/precipitation.md#drawing)) |

Only a rain streak turns to the eye. The particle keeps its own [trail](../../skyrim/rendering/particles.md#strips),
so a trail moves with a system that is not in world space. The buffer holds one instance per trail
point and ribbon: the place, the width, the side, the colour, and U. The vertex shader reads the
next instance as the other end of the band.

## Lightning

The game's rules for building a lightning bolt are on [the Skyrim
page](../../skyrim/rendering/particles.md#lightning). `openskycli nif <path> --controllers` lists
the controller IDs of a mesh.

OpenSky's own choices here:

- A sequence that leaves the generation unset keeps the bolt as the sequence before left it:
  shown or hidden, with the same tree and the same track values.
- Before an effect graph plays a sequence, the bolt follows the default sequence, picked among
  the sequences that key the generation ([sequences](#sequences)).
- The other four values (subdivisions, branches, branch variation, length variation) have no
  interpolator ID in the vanilla files, so only the controller's own interpolators can key
  them.
- One bolt tree draws at most 2,048 quads. A bolt with more segments than fit is drawn with
  fewer segments.

## Mesh particles

An `NiMeshParticleSystem` draws the meshes of its pool node at each live particle, as an
effect placement, instead of a square. Each particle turns by its rotation angle about its
own axis: the rotation modifier's axis, or with random axis set, a random axis chosen at
birth. The particle size scales the mesh. The systems of effects and those placed in a cell
draw this way.

## Emitters on moving nodes

A system knows the names of the nodes above it. When an effect model or a placed mesh moves a node,
by a controller, a lag bone, or its effect graph, a system below that node emits where the node is
now. An emitter, a gravity, drag, or bomb modifier, and a collider also know the names of their own
object and of the nodes above it. `ParticleSimulator.movement(of:)` gives how far that object moved
from its rest, in the space of the system at rest. The inherit velocity modifier names an inherit
object; a new particle takes that node's velocity, such as a weapon tip's, not the system's.

`MountedParticles` holds a system of a placed mesh, or a system of the model at one of its add-on
nodes. The mesh's own systems also play the sequences of its behaviour graph or script. An add-on
system only moves with its node.

A `SequenceMaterialDrive` keeps the shader values that the running sequences wrote. Each posed model
copy and each particle system has its own, and the draw reads it.

## Wind

The renderer publishes the blended weather wind, and every live frame passes it to the active
`BSWind` modifiers, a [quarter turn](../../skyrim/sky/weather.md#wind) from the drift of the rain.
Calm or no weather is zero. The far-to-near sort is the player setting
`rendering.particleSorting`, which the launcher's Graphics page shows.
