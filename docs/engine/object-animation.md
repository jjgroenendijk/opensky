---
type: Subsystem
title: Object animation
description: How traps, doors, and levers run the Havok behaviour graph their mesh names, how
  doors without a graph play their mesh's Open and Close sequences, how placed meshes play their
  free-running node controllers, and how Papyrus drives them.
tags: [engine, animation, behavior, scripting, app-ui]
---

# Object animation

A swinging blade, a Nordic door, or a lever moves through a Havok behaviour graph, the same
kind of graph the player runs ([behaviour runtime](behavior-runtime.md)). Its mesh
names the graph, and its script raises the graph's events.

## Finding the graph

A cell build looks only at `ACTI` and `DOOR` references. Their mesh may hold a
`BSBehaviorGraphExtraData` block ([NIF](../formats/nif.md#bsbehaviorgraphextradata)). It
names a project file under `meshes\`. The rest of the set is read relative to the project's
folder:

| File | Read from | Example for `trapbladeswinging01.hkx` |
| --- | --- | --- |
| Project | `hkbProjectStringData` character list | `characters\character00.hkx` |
| Character | `hkbCharacterStringData` behaviour, rig, clips | `behaviors\behavior00.hkx` |
| Rig | `hkaSkeleton`, one bone per moving part | `characterassets\trapbladeswinging01_skeleton.hkx`, bone `Blade01` |
| Clips | the character's animation names | `animations\trapbladeswinging01_trigger.hkx` |

Confirmed on the install: about 40 object projects, among them the traps, Nordic doors,
portcullises, levers, and Dwemer machines. The blade's graph declares the events `Loop`,
`Reset`, `Single`, `Off`, and `Apex`.

The build decodes the set on the build queue and keeps it per project. A failed set is logged
once and the object stays static.

## Drawing the moving part

Each moving part is a node of the mesh with the same name as a rig bone. The build loads the
reference its own copy of the mesh, and binds each shape below such a node to that node. The
shape's transform becomes relative to the node, so at the node's rest transform the shape
draws where the file put it. A shape under no rig bone stays still. The math is the one a
weapon uses ([actor resolution](actor-resolution.md)).

The copy is per reference, because each object poses its own skinning palette. Its pose
comes from a pose buffer, the same one the player body reads.

## Running the graph

`ObjectBehaviorCoordinator` runs on the main actor in the world update. In reference order it
starts a graph for each new object, drops the graphs of departed cells, steps each graph, and
publishes its bones. Clips load off the main actor and arrive at the next step.

An object never walks, so no bone is a root whose travel is taken out of the pose. A rebuilt
cell brings a new pose buffer. The object keeps its graph, its state, and the waits on it, and
poses the new buffer, so a lever pulled just before a rebuild still ends its pull.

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
| `PlayGamebryoAnimation` | Plays a named sequence of the mesh ([details](papyrus-world-reads.md#playgamebryoanimation)) | The same |
| `Debug.SendAnimationEvent(ref, event)` | Raises the event on `ref` | Does nothing |
| `GetAnimationVariableBool`, `Int`, `Float` | Reads the graph variable | Fails |
| `SetAnimationVariableBool`, `Int`, `Float` | Writes the graph variable | Fails |

`PlayAnimationAndWait` in the game:

```mermaid
flowchart TD
    A["PlayAnimationAndWait(event, done)"] --> B{"Actor?"}
    B -- yes --> R[Return at once]
    B -- no --> C{"Graph accepts the event?"}
    C -- no --> R
    C -- yes --> D{"3D loaded?"}
    D -- no --> R
    D -- yes --> E["Wait for done from this object<br/>names compare without case"]
    E --> F[Return true]
```

So a wait for `trans02` ends on `Trans02`. What the game does when the object unloads during a
wait was not found.

A wait ends with true when the event fires, and with false when the object's cell unloads.
Every event a graph fires also reaches `OnAnimationEvent` of the scripts that registered
for it. `PlayAnimation` of an event the graph does not declare falls back to the answer
without a graph, so a script never waits for an event that cannot come.

A variable read or write converts between the graph's type and the type the native names,
as a Papyrus cast does: true is 1, and any number other than 0 is true. A variable the graph
does not declare fails the native, so the script gets the default value.

## Mesh sequences

A graph state can play a `BGSGamebryoSequenceGenerator`. It names an `NiControllerSequence` of
the object's own mesh, such as `AnimIdle` of the windmill fan
`architecture\farmhouse\farmhousewindmill\farmhousewindmillfan.nif`. Confirmed on the install:
91 behaviour files use the generator, among them windmills, forges, wayshrines, and traps.

The rig of a graph mesh poses each node a sequence of the mesh moves. Each step, the
coordinator samples every sequence the graph's generators played, at the seconds since the
graph reached it. A loop wraps and a clamp holds its last key. A sequence the graph comes back
to starts again at its first key. Each text key the sequence passes goes to the graph as an
event ([effect graphs](effect-graphs.md#sequence-text-keys)).

In the game a generator plays its sequence at the sequence's own `NiControllerSequence`
frequency, on the graph's clock. The game advances an object's graph once per frame by the world
frame time times the target time multiplier, and by a kill-camera factor while that camera is on.
The mesh's controller manager is off, so a sequence is never advanced twice in a frame. A clamp
sequence plays once. A mesh
that names `GenericBehaviors\IdlePlayIdle.hkx` holds the one-frame `AnimIdle` pose until the
event `PlayAnim01`, plays `AnimPlay`, and goes back to idle at the text key `end`. The bird flock
on the opening road works this way
([opening cart ride](opening-cart-ride.md#the-birds-on-the-road)).

## Moving collision

A graph object's collision moves with its bones. The cell build takes the object's solid bodies
out of the static set and groups each one by the rig bone its node moves with: the node with
the bone's name, or its nearest such ancestor. After each graph step, each group moves by its
bone's move from the node's rest transform. A body on no bone stays where it is. Sequence doors
use the same path with their leaves ([Sequence doors](#sequence-doors)).

The swinging blade's body moves with `Blade01`, so the player cannot walk through the blade. The
blade's hit still comes from trap contact ([traps](traps.md#trap-contact)).

Activators, doors, furniture, containers, and moving statics are checked for a graph. A furniture
graph also runs on the events of the actor that uses it
([furniture graphs](furniture.md#the-furniture-graph)).

The Helgen tower wall `DragonTowerHole01` has 11 collision bodies on `Chunk02` to `Chunk12`, with
mass 0, on layer 2 `ANIMSTATIC`, collision-object flags `0x89`. Its graph's `open.hkx` moves
exactly those bones, so the hole opens for the player as the pieces fall. `Chunk01` has no body.
The two mesh sequences, `playanim02` (11.667 s) and `playanim01` (0.3 s, the end pose), move only
effect nodes and emitters. A graph of a reference that is not an actor runs only while its 3D is
loaded and seen, so a culled tower waits to collapse.

## Where OpenSky differs

- `BGSGamebryoSequenceGenerator` plays its sequence whole. Its blend mode and percent are read
  but not used.
- In a graph mesh, a node that only a mesh sequence moves draws in motion, but its collision stays
  at rest. The game moves such bodies every frame.
- The Helgen east gate opens on screen, but its leaf collision stays closed across the road
  ([#2820](https://github.com/jjgroenendijk/opensky/issues/2820)).

## Sequence doors

Most doors have no behaviour graph. Their mesh moves its leaves with two
`NiControllerSequence` blocks named `Open` and `Close` ([NIF sequences](../formats/nif-sequences.md)).
Each sequence has one transform track per leaf node, and text keys such as
`0.0 Sound: DRSWoodGateHelgenOpen`. The name after `Sound:` is the editor ID of an `SNDR`.
Confirmed on the install: the Helgen gate `Clutter\Helgen\HelgenGate01.nif` moves `DoorLeft`
and `DoorRight` over 4 seconds, and Solitude, Windhelm, Riften, Markarth, and Dwemer doors use
the same two names.

A cell build treats a `DOOR` or `CONT` reference as a sequence door when its mesh names no
behaviour graph and has both sequences. A chest lid opens this way, such as
`clutter\containers\chest01\chest01.nif`. Like an object with a graph, it
draws its own node-skinned copy, with one root bone per leaf node.

The open state is the reference's activation state in the world state, so a save keeps it.
`ONAM` ("Open by Default") starts it open. The use key toggles it, unless the door is locked
or its activation is blocked. `SetOpen` writes it, and `SetOpen(true)` also unlocks the door
([SetOpen](https://ck.uesp.net/wiki/SetOpen_-_ObjectReference)).

`SequenceDoorCoordinator` follows that state on the main actor, in reference order:

- A door that loads is placed at the end of its open or close sequence, with no sound.
- A changed state plays the other sequence. A door that turns back part way starts the other
  sequence as far from its end as it was from its start.
- Each text key the sequence passes goes to the animation event coordinator, which plays
  `Sound:` keys ([animation events](animation-events.md)).
- A rebuilt cell brings a new pose buffer. The door keeps its motion and poses the new buffer.

In the game, the door jumps to the end pose with no motion in two cases: its 3D loads with the
name `Open` or `Close` recorded on the reference, or the 3D is loaded but the door's cell is not
attached. The jump plays the target sequence at its end time and stops it, records the name, and
marks every collision body under the door for a reset. On the next physics update each leaf body
is set straight to its leaf's end place. A `SetOpen` or an activation that comes before the 3D or
its sequences exist only records the name, so the 3D later loads in the end pose with its bodies
there. In a loaded, attached cell the new sequence plays from its first key, and the leaf bodies
follow their nodes on every physics step and stay at the end place after the sequence ends.

In the game, `SetOpen(true)` activates the door only when it is closed or closing, which starts
the open. It then records the name `Open` on the reference, so a 3D that loads later shows the
open pose. `SetOpen(false)` works the same way with `Close`. To start a sequence, the door stops
the other one and starts the new one at full weight from its first key.

The Helgen gate's sequences, both clamp at frequency 1, with quadratic keys at each end:

| Sequence | Length | Leaves | Sound key |
| --- | --- | --- | --- |
| `Open` | 4.0 s | `DoorLeft` turns about its vertical axis from 0 to -2.002 radians (-114.7 degrees), `DoorRight` from 0 to 2.192 radians (125.6 degrees) | `DRSWoodGateHelgenOpen` at 0 s |
| `Close` | 2.967 s | Both leaves turn back to 0 | `DRSWoodGateHelgenClose` at 0 s |

The hinges sit at local x -219.5 and 218.7, at height 256. Both leaves swing to the mesh's -Y side.
For the east gate `000AA79F`, turned 90 degrees, that is world -X, into the town, and the hinges are
at about y -79132 and -79570.

The mesh has a fixed frame body on the static layer at its root, and one keyframed body per leaf
on the animated-static layer, flagged to follow its node. The frame body is two posts, each 24 by
24 by 254 units, at x -244.1 to -219.8 and 220.4 to 244.6, y -11.9 to 11.9: each of the six
chunks of its compressed mesh holds one quad of each post, as two strips of four. So the doorway
between the posts has no frame collision. Each chunk's bounds still span the doorway, so a tool
that lists shapes by their bounds shows the frame there. The game never removes, moves, or turns
off the frame body of a door or a container; an open door lets actors through only where its
mesh has no collision. On each world update, each leaf body is
driven to its node's new place, so the collision turns with the leaf from the first frame of
`Open` to its end, at most one physics step behind. The frame body never moves. The
animated-static layer collides with character bodies and with the props layer of a cart, so an
open gate's leaves are solid to actors and carts, and a moving leaf pushes them aside.

`GetOpenState` answers 1 open, 2 opening, 3 closed, or 4 closing
([GetOpenState](https://ck.uesp.net/wiki/GetOpenState_-_ObjectReference)). A door told to move
answers opening or closing at once, before its next step.

The cell build takes each sequence door's collision out of the static set. It places the
door's solid bodies again and groups them by the leaf their node moves with. Each collision
query moves a leaf's shapes by the leaf's move from rest, so an open gate does not block the
path. A body on no leaf, such as a frame, stays where it is.

A load door plays its open sequence while the load-door hold runs, then the transition starts.
It is never saved open. A container lid opens while the container menu shows that container.
Each text key also reaches Papyrus `OnAnimationEvent`, as a graph's events do.

`GetOpenState` answers 0 for a resident reference that cannot open: one whose use action is
neither open nor search.

## Node controllers

Some placed meshes move a node with a controller that plays on its own clock, outside any
sequence ([NIF controllers](../formats/nif-controllers.md#what-opensky-does-with-them)). Examples on
the install: the hawk of `effects\fxbirdoprey02.nif` that circles a path, and the moths that fly
a banked path beside a lag bone in `dlc01\effects\ambient\dlc1fxambbeamgladespot.nif`.

In the game, every frame runs the time controllers of each visible animated reference's nodes
on one absolute game clock: the running sum of the world frame time, which stops while the game
is paused. When a behaviour graph is attached to the reference, the game turns off the mesh's
controller manager and stops its sequences, and the graph's sequence generators play them instead.
A controller outside every sequence still plays on the game clock. A clamped controller whose
span has passed on that clock holds its end pose.

For example, the hub of the Dwemer astrolabe, `dungeons\dwemer\animated\astrolabe\hub\dweastrolabehub01.nif`,
has 18 transform controllers on its arms and lenses, clamped to spans of 11.5 to 40 seconds,
and none of its 30 sequences moves those nodes. The forge marker
`furniture\blacksmithforgemarker.nif` carries 149 controllers on the nodes of a preview smith,
whose shapes are hidden, and its five sequences move only the forge parts.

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
([billboard nodes](../formats/nif-sequences.md#billboard-nodes)), and the nodes below it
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
