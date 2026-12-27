---
type: Game Behaviour
title: Object animation
description: How traps, doors, and levers run the Havok behaviour graph their mesh names, the files of
  that graph, PlayAnimationAndWait, sequence generators, sequence doors, and node
  controllers in the game.
tags: [engine, animation, behavior, scripting, app-ui]
---

# Object animation

A swinging blade, a Nordic door, or a lever moves through a Havok behaviour graph, the same
kind of graph the player runs ([behaviour runtime](behavior-runtime.md)). Its mesh
names the graph, and its script raises the graph's events.

## Finding the graph

The mesh of an `ACTI` or `DOOR` reference may hold a `BSBehaviorGraphExtraData` block
([NIF](../formats/nif.md#bsbehaviorgraphextradata)). It names a project file under `meshes\`. The
rest of the set is read relative to the project's folder:

| File | Read from | Example for `trapbladeswinging01.hkx` |
| --- | --- | --- |
| Project | `hkbProjectStringData` character list | `characters\character00.hkx` |
| Character | `hkbCharacterStringData` behaviour, rig, clips | `behaviors\behavior00.hkx` |
| Rig | `hkaSkeleton`, one bone per moving part | `characterassets\trapbladeswinging01_skeleton.hkx`, bone `Blade01` |
| Clips | the character's animation names | `animations\trapbladeswinging01_trigger.hkx` |

Confirmed on the install: about 40 object projects, among them the traps, Nordic doors,
portcullises, levers, and Dwemer machines. The blade's graph declares the events `Loop`,
`Reset`, `Single`, `Off`, and `Apex`.

## Papyrus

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

## Mesh sequences

A graph state can play a `BGSGamebryoSequenceGenerator`. It names an `NiControllerSequence` of the
object's own mesh, such as `AnimIdle` of the windmill fan
`architecture\farmhouse\farmhousewindmill\farmhousewindmillfan.nif`. Confirmed on the install: 91
behaviour files use the generator, among them windmills, forges, wayshrines, and traps. A generator
plays its sequence at the sequence's own `NiControllerSequence` frequency, on the graph's clock.
Its weight follows the generator's blend mode ([blended sequences](#blended-sequences)), with no
ease in or out. It sets no bones, so it takes no share of a clip it is blended with ([bones nobody
sets](behavior-runtime.md#bones-nobody-sets)). A name the mesh does not have plays nothing and
gives no error. The time starts at 0 when the generator starts and wraps at the sequence length
when the sequence loops. The generator's own events fire when the time passes them. A "delayed
activate" flag puts the start off until the first update. The game advances an object's graph once
per frame by the world frame time times the target time multiplier, and by a kill-camera factor
while that camera is on. A sequence writes only the nodes it has tracks for, and only the keyed
parts: position, rotation, or scale. The graph writes the position and rotation of every skeleton
bone, but not the scale. The sequence is written later in the frame, so it wins on a node both
write. The mesh's controller manager is off, so a sequence is never advanced twice in a frame. A
clamp sequence plays once. A mesh that names `GenericBehaviors\IdlePlayIdle.hkx` holds the
one-frame `AnimIdle` pose until the event `PlayAnim01`, plays `AnimPlay`, and goes back to idle at
the text key `end`. The bird flock on the opening road works this way ([opening cart
ride](../world/opening-cart-ride.md#the-birds-on-the-road)).

### Blended sequences

In every graph update, just before the sequence moves to its new time, the game sets the weight of
the sequence, held between 0 and 1:

| Blend mode | Weight |
| --- | --- |
| 0, none, or an unknown value | 1 |
| 1, percent | The percent |
| 2, one minus percent | 1 minus the percent |

A percent can be bound to a graph variable, and a change of the variable then works at the next
update. The weights of the graph's own blenders are not used.

The game mixes per target: one part of a node, one shader value, or one emitter value. When only
one running sequence writes a target, the target gets the full value, even at weight 0. When
several write it, the highest priority takes all, and each share among equal priorities is the
weight divided by the sum of the weights. When the sum is 0, nothing is written. A sequence without
keys for one part, such as the scale, is left out of the mix of that part only.

Positions, scales, and floats are weighted means. A rotation is a weighted sum of quaternions,
turned to the short way first and made unit length after. A yes-or-no value, such as "emitter on",
is yes from a weighted mean of 0.5 up. The rule is the same for a placed object and for a
projectile model.

Example: `FireSprayFX01.nif` at a flame length of 0.5 plays `mSprayLong` and `mSprayShort` at 0.5
each. Its `Mover00` is at 800 in one and at 110 in the other, so it stands at 455.

## Moving collision

The Helgen tower wall `DragonTowerHole01` has 11 collision bodies on `Chunk02` to `Chunk12`, with
mass 0, on layer 2 `ANIMSTATIC`, collision-object flags `0x89`. Its graph's `open.hkx` moves
exactly those bones, so the hole opens for the player as the pieces fall. `Chunk01` has no body.
The two mesh sequences, `playanim02` (11.667 s) and `playanim01` (0.3 s, the end pose), move only
effect nodes and emitters. A graph of a reference that is not an actor runs only while its 3D is
loaded and seen, so a culled tower waits to collapse.

## Sequence doors

Most doors have no behaviour graph. Their mesh moves its leaves with two `NiControllerSequence`
blocks named `Open` and `Close` ([NIF sequences](../formats/nif-sequences.md)). Each sequence has
one transform track per leaf node, and text keys such as `0.0 Sound: DRSWoodGateHelgenOpen`. The
name after `Sound:` is the editor ID of an `SNDR`. Confirmed on the install: the Helgen gate
`Clutter\Helgen\HelgenGate01.nif` moves `DoorLeft` and `DoorRight` over 4 seconds, and Solitude,
Windhelm, Riften, Markarth, and Dwemer doors use the same two names. `ONAM` ("Open by Default")
starts it open. The use key toggles it, unless the door is locked or its activation is blocked.
`SetOpen` writes it, and `SetOpen(true)` also unlocks the door
([SetOpen](https://ck.uesp.net/wiki/SetOpen_-_ObjectReference)).

The door jumps to the end pose with no motion in two cases: its 3D loads with the
name `Open` or `Close` recorded on the reference, or the 3D is loaded but the door's cell is not
attached. The jump plays the target sequence at its end time and stops it, records the name, and
marks every collision body under the door for a reset. On the next physics update each leaf body
is set straight to its leaf's end place. A `SetOpen` or an activation that comes before the 3D or
its sequences exist only records the name, so the 3D later loads in the end pose with its bodies
there. In a loaded, attached cell the new sequence plays from its first key, and the leaf bodies
follow their nodes on every physics step and stay at the end place after the sequence ends.

`SetOpen(true)` activates the door only when it is closed or closing, which starts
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
mesh has no collision. The frame body never moves. The
animated-static layer collides with character bodies and with the props layer of a cart, so an
open gate's leaves are solid to actors and carts, and a moving leaf pushes them aside.
`GetOpenState` answers 1 open, 2 opening, 3 closed, or 4 closing
([GetOpenState](https://ck.uesp.net/wiki/GetOpenState_-_ObjectReference)). A door told to move
answers opening or closing at once, before its next step.
`GetOpenState` answers 0 for a resident reference that cannot open: one whose use action is
none of activate, open, and search. So an activator, such as a lever, has an open state too.

## Node controllers

Some placed meshes move a node with a controller that plays on its own clock, outside any
sequence (NIF controllers). Examples on
the install: the hawk of `effects\fxbirdoprey02.nif` that circles a path, and the moths that fly
a banked path beside a lag bone in `dlc01\effects\ambient\dlc1fxambbeamgladespot.nif`.
Every frame runs the time controllers of each visible animated reference's nodes
on one absolute game clock: the running sum of the world frame time, which stops while the game
is paused. When a behaviour graph is attached to the reference, the game turns off the mesh's
controller manager and stops its sequences, and the graph's sequence generators play them instead.
A controller outside every sequence still plays on the game clock. A clamped controller whose
span has passed on that clock holds its end pose.

For example, the hub of the Dwemer astrolabe,
`dungeons\dwemer\animated\astrolabe\hub\dweastrolabehub01.nif`, has 18 transform controllers on its
arms and lenses, clamped to spans of 11.5 to 40 seconds, and none of its 30 sequences moves those
nodes. The forge marker `furniture\blacksmithforgemarker.nif` carries 149 controllers on the nodes
of a preview smith, whose shapes are hidden, and its five sequences move only the forge parts.
