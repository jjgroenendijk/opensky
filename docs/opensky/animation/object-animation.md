---
type: Subsystem
title: Object animation
description: How OpenSky builds and drives the object behaviour graphs, sequence doors, and node
  controllers, and how Papyrus natives answer with and without a graph.
tags: [engine, animation, behavior, scripting, app-ui]
---

# Object animation

The game's rules are on [the Skyrim page](../../skyrim/animation/object-animation.md).

## Finding the graph

A cell build looks at `ACTI`, `DOOR`, `FURN`, `CONT`, and `MSTT` references.

The build decodes the set on the build queue and keeps it per project. A failed set is logged
once and the object stays static.

## Drawing the moving part

Each moving part is a node of the mesh with the same name as a rig bone. The build loads the
reference its own copy of the mesh, and binds each shape below such a node to that node. The
shape's transform becomes relative to the node, so at the node's rest transform the shape
draws where the file put it. A shape under no rig bone stays still. The math is the one a
weapon uses ([actor resolution](../actors/actor-resolution.md)).

The copy is per reference, because each object poses its own skinning palette. Its pose
comes from a pose buffer, the same one the player body reads.

## Running the graph

`ObjectBehaviorCoordinator` runs on the main actor in the world update. In reference order it
starts a graph for each new object, drops the graphs of departed cells, steps each graph, and
publishes its bones. Clips load off the main actor and arrive at the next step.

An object never walks, so no bone is a root whose travel is taken out of the pose. A rebuilt
cell brings a new pose buffer. The object keeps its graph, its state, and the waits on it, and
poses the new buffer, so a lever pulled just before a rebuild still ends its pull. The clocks of the
mesh's sequences run on too, so a wall that broke does not break again.

A clip trigger at time 0 fires on the update that starts the clip, as an annotation at 0 does.
The Nordic retractable bridge so plays `DRSRetractableBridgeWoodDownA` as it starts to lower,
`DRSRetractableBridgeWoodDownB` at `SoundNode01` 1.667 seconds in, and fires `Trans02` at the
end of its 3-second clip.

## Papyrus

| Native | With a graph | Without a graph |
| --- | --- | --- |
| `PlayAnimation(event)` | Raises the event, answers true | Answers true at once |
| `PlayAnimationAndWait(event, done)` | Raises `event`, waits until the graph fires `done` | Answers true at once |
| `WaitForAnimationEvent(done)` | Waits until the graph fires `done` | Waits one second, answers true |
| `PlayGamebryoAnimation` | Plays a named sequence of the mesh ([details](../scripting/papyrus-world-reads.md#playgamebryoanimation)) | The same |
| `Debug.SendAnimationEvent(ref, event)` | Raises the event on `ref` | Does nothing |
| `GetAnimationVariableBool`, `Int`, `Float` | Reads the graph variable | Fails |
| `SetAnimationVariableBool`, `Int`, `Float` | Writes the graph variable | Fails |

A wait ends with true when the event fires, and with false when the object's cell unloads.
Every event a graph fires also reaches `OnAnimationEvent` of the scripts that registered
for it. `PlayAnimation` of an event the graph does not declare falls back to the answer
without a graph, so a script never waits for an event that cannot come.

A variable read or write converts between the graph's type and the type the native names,
as a Papyrus cast does: true is 1, and any number other than 0 is true. A variable the graph
does not declare fails the native, so the script gets the default value.

## Mesh sequences

The rig of a graph mesh poses each node a sequence of the mesh moves. Each step, the
coordinator samples every sequence the graph's generators played, at the seconds since the
graph reached it. A loop wraps and a clamp holds its last key. A sequence the graph comes back
to starts again at its first key. Each text key the sequence passes goes to the graph as an
event ([effect graphs](../../skyrim/animation/effect-graphs.md#sequence-text-keys)).

## Moving collision

A graph object's collision moves with its bones. The cell build takes the object's solid bodies
out of the static set and groups each one by the rig bone its node moves with: the node with
the bone's name, or its nearest such ancestor. After each graph step, each group moves by its
bone's move from the node's rest transform. A body on no bone stays where it is. Sequence doors
use the same path with their leaves ([Sequence doors](#sequence-doors)).

A reference hung from the object by `XATR` has a group of its own. `AttachedReferenceFollower` keeps
the pose the attach node had in the first frame that both references were loaded. The child's model
and its group move by the node's move since that pose.

The swinging blade's body moves with `Blade01`, so the player cannot walk through the blade. The
blade's hit still comes from trap contact ([traps](../physics/traps.md#trap-contact)).

Activators, doors, furniture, containers, and moving statics are checked for a graph. A furniture
graph also runs on the events of the actor that uses it
([furniture graphs](../../skyrim/world/furniture.md#the-furniture-graph)).

## Sequence doors

A cell build treats a `DOOR` or `CONT` reference as a sequence door when its mesh names no
behaviour graph and has both sequences. A chest lid opens this way, such as
`clutter\containers\chest01\chest01.nif`. Like an object with a graph, it
draws its own node-skinned copy, with one root bone per leaf node.
The open state is the reference's activation state in the world state, so a save keeps it.

`SequenceDoorCoordinator` follows that state on the main actor, in reference order:

- A door that loads is placed at the end of its open or close sequence, with no sound.
- A changed state plays the other sequence. A door that turns back part way starts the other
  sequence as far from its end as it was from its start.
- Each text key the sequence passes goes to the animation event coordinator, which plays
  `Sound:` keys ([animation events](animation-events.md)).
- A rebuilt cell brings a new pose buffer. The door keeps its motion and poses the new buffer.

On each world update, each leaf body is driven to its node's new place, so the collision turns with
the leaf from the first frame of `Open` to its end, at most one physics step behind.

The cell build takes each sequence door's collision out of the static set. It places the
door's solid bodies again and groups them by the leaf their node moves with. Each collision
query moves a leaf's shapes by the leaf's move from rest, so an open gate does not block the
path. A body on no leaf, such as a frame, stays where it is.

A used load door plays its open sequence. At its end the coordinator reports `loadDoorOpened`, which
starts the fade, and the door closes again ([the load door
fade](../../skyrim/world/doors.md#the-load-door-fade)). `ObjectAnimationWorldAdapter` stores the door
as open from the use until that report. A load door that a script opened, or that was placed open,
rests open. `CellStreamer` asks `isLoadDoorOpen` before it sends the use event, because the event
closes the door, and then starts no transition. The build behind the
door starts at the use, so a door that leaves while it opens, or a second door, drops that build. A
load door with only a behaviour graph gets the event `Open`, and the fade starts at once. A container
lid opens while the container menu shows that container.
Each text key also reaches Papyrus `OnAnimationEvent`, as a graph's events do.

## Node controllers

A cell build gives a reference such a mesh when no object graph and no door sequence animates
it, and its mesh has an active controller with more than one key on a named node. A mesh that
names a behaviour graph keeps its lag bones and the controllers on nodes that none of its
sequences moves. Where the graph's own skeleton names such a node, the graph's pose wins,
so the astrolabe hub moves its arms through its graph. A lag bone still trails, as on the magic
beam `magic\absorbbeam01.nif`. Many actor skeletons carry active controllers with a single key,
which hold the rest pose and are skipped.
Like a sequence door, such a mesh draws its own node-skinned copy, with one root bone per moved
node at its model-frame rest. The cell build reads each mesh once, and parses it only when its
bytes name `NiTransformController` or `BSLagBoneController`.

A mesh whose only moving nodes are billboards needs no copy. The static vertex shader
turns each rigid shape below an `NiBillboardNode` to the camera
([scene drawing](../rendering/scene-drawing.md#billboard-shapes)), so every reference of a
torch or a window glow shares one GPU mesh and one instanced draw. A billboard-only mesh
still takes the copy in three cases: a billboard sits below another billboard, a particle
system sits below a billboard and must move with it, or a controller or sequence also
plays. Then the mesh has one root bone per named billboard node. After the controllers,
each billboard node turns to the free-fly camera by its mode
([billboard nodes](../rendering/nif-sequences.md#billboard-nodes)), and the nodes below it
follow. The cell build also parses a mesh whose bytes name `NiBillboardNode`. The
billboards of a reference that an object graph or a door sequence animates turn as
graph or door bones. The "Animated objects" setting off stops the controller clock, but
billboards keep turning, because they follow the camera, not time. Effect models turn
their billboard bones the same way.

`NodeControllerCoordinator` steps each such mesh on the main actor, in reference order, after the
sequence doors. All meshes share one controller clock, the sum of the frame times while
the "Animated objects" setting is on; a mesh that loads starts at it, as in the game. The object
graph coordinator keeps the same clock for the controllers of graph meshes. Lag bones trail the
reference's placement, and bone LOD measures from the camera to the reference. The "Animated
objects" setting turns the node controllers off with the object graphs.

`openskycli game state nodes` lists the references that play node controllers. With a
reference, it lists each driven node: its position and forward axis in the mesh, its controllers,
whether one is active, and whether bone LOD froze it. A billboard node lists
`NiBillboardNode mode <n>` as its controller. A mesh whose billboards the vertex shader
turns is not listed. `openskycli render` prints its draws as `billboard draws`.
