---
type: Subsystem
title: Furniture
description: How the player and package actors sit in chairs and lie in beds - the seats a
  FURN reference has, which seat an actor takes, standing up, and the furniture natives.
tags: [engine, furniture, packages, papyrus]
---

# Furniture

A piece of furniture is a `FURN` reference. An actor uses one of its seats: it sits on a
chair, lies in a bed, or leans on a wall. The player uses a chair by activating it. A Sit or
Sleep package uses its target the same way. One ledger of seats serves both, so two actors
never share a seat.

## Seats

A furniture mesh marks each seat with its `BSFurnitureMarkerNode` block
([NIF](../formats/nif.md#bsfurnituremarkernode)). Each marker gives a position, a heading, an
animation type (1 sit, 2 sleep, 4 lean), and the sides an actor may enter from (1 front,
2 behind, 4 right, 8 left, 16 up). The `FURN` record changes the markers
([UESP "Skyrim Mod:Mod File Format/FURN"](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/FURN)):

| Field | Meaning |
| --- | --- |
| `MNAM` bits 0 to 23 | The markers the record uses. A marker whose bit is clear is no seat |
| `ENAM` | A marker index; the `NAM0` and `FNMK` after it belong to that marker |
| `NAM0` | Entry sides the record turns off for the marker (the second `uint16`) |
| `FNMK` | A keyword. Only an actor whose base `NPC_` has it (`KWDA`) may use the seat |

`MNAM` matters for double beds. `CommonBedDouble01L` (`000F5101`) has `MNAM` `0x88000001`
and `CommonBedDouble01R` (`000F5102`) has `0x88000002`: both use the double bed mesh, and
each record turns on one side. Observed in `Skyrim.esm`: of the 400 uncompressed `FURN`
records, 18 two-marker records turn on only one marker. `NAM0` is rare. `ExecutionerChoppingBlock` (`0002E8EB`)
turns off the right side of marker 0.

## Which seat an actor takes

The ledger picks a free seat by these rules, in order:

- A switched-off seat, a seat held by another actor, and a keyed seat the actor lacks the
  keyword for are never taken.
- A keyed seat the actor has the keyword for comes first.
- A seat of the wanted animation type comes next: sleep for a Sleep package, sit for a Sit
  package. The player and `debug sit` want no type.
- Among equal seats, the one nearest the actor wins.

Example: `ExecutionerChoppingBlock` has three markers. Marker 0 has the keyword
`isExecutioner` and marker 2 `isExecutionerGuard`; marker 1 has none, so the prisoner gets it.
The keyword rule is OpenSky's reading of the record.

A package reserves its seat when its procedure starts, before the actor walks there. Leaving
the package frees the seat, even when the actor never sat down.

## Arriving at the seat

In the game, a walk counts as arrived by the kind of goal it walks to. A flyer at a perch never
arrives this way: it is seated only by a perch landing or the instant entry
([dragon flight](dragon-flight.md#the-flight-path)).

- A furniture reference: the arrival radius is the larger of the game's furniture radius (150
  units) and the radius the walk asks for.
- An X marker or a heading marker: the marker radius, 50 units. A heading marker allows 5
  degrees of facing, and an idle marker 1 degree.
- Any other reference: the larger of `fAIDistanceRadiusMinLocation` (100 units) and the radius
  the walk asks for, and a facing of 5 degrees (`fDefaultAngleTolerance`). In combat the facing
  is 1 degree.
- The radius is measured on the ground plane only. Arrival also needs the height difference to
  be at most the larger of `fAIMinLocationHeight` (100 units) and the radius the walk asks for.
- A walk to a furniture entry marker asks to end facing the marker's heading. The allowed
  difference is the game's furniture angle, 10 degrees. The entry clip starts after
  that.

How the actor gets onto the entry point, most likely:

- An NPC is not moved by hand. It gets a path to the entry point with a radius of 50 units, the
  marker's heading as the end heading, and 10 degrees allowed. So the movement system turns it
  while it arrives, at its normal turn speed, 2π radians a second. It has arrived within 50 units
  of the point.
- The player's movement is stopped, and the player is placed exactly on the entry point with the
  marker's heading.
- An actor in one furniture state that is already within 50 units on the ground plane is stopped
  and placed on the point.

```mermaid
flowchart TD
    W[Walk toward the goal] --> K{Goal kind}
    K -- furniture --> F[radius = max of furniture radius and asked radius]
    K -- X marker or heading marker --> M[marker radius and angle]
    K -- other --> D[default radius and angle]
    F --> R{Within radius<br/>and height limit?}
    M --> R
    D --> R
    R -- no --> W
    R -- yes --> E{Entry marker goal?}
    E -- no --> Done[Arrived]
    E -- yes --> T{Heading within<br/>the furniture angle?}
    T -- no --> Turn[Turn toward the marker heading] --> T
    T -- yes --> Clip[Play the entry clip]
```

OpenSky builds the furniture part of this:

- A walk to a seat that gives up inside the furniture radius counts as arrived. The radius is
  the larger of the furniture radius and the radius the package asks for. A walk that reaches
  the end of its path arrives as before.
- At the seat, the actor turns to the seat's heading at the normal turn speed. The entry clip
  starts when the turn left is inside the furniture angle.
- The player and a flying dragon do not turn first.
- An NPC's behaviour graph hears that the walk stopped before the entry idle reaches it. An
  entry raised while the graph still walks waits for the update after `moveStop`, because the
  walk states do not take it.

`openskycli gmst` prints the two settings. The height limit, and how long OpenSky waits for
a blocked turn, are OpenSky's choices ([unverified values](unverified-values.md)). Other
walk goals keep OpenSky's own arrival distance.

## Sitting down and standing up

On arrival the actor's root is set below the seat's point, at the furniture's own height,
facing the marker heading plus the reference's own z rotation. The marker itself sits on the
seat, but the furniture clips put the root on the floor. Observed on the install:

| Data | Height |
| --- | --- |
| `CommonChair02L` reference `000914E3` (Bannered Mare), its origin | floor |
| Its marker | 34 above the origin |
| `NPC COM` in `male\chair_idlebasevar1.hkx` | 39 above the clip root |
| `NPC COM` in `bed_leftsleep.hkx` | 53 above the clip root |
| `NPC COM` in `bedroll_leftsleep.hkx` | 18 above the clip root |
| `NPC COM` standing, first frame of `bed_leftenter.hkx` | 69 above the clip root |
| `WoodenBarStool.nif` marker, and `NPC COM` in `aobarstoolidle.hkx` | 49, and 55 |
| `WindhelmThrone.nif` marker, and `NPC COM` in `special_jarlchairidlecrossarm.hkx` | 34, and 39 |
| `SitLedgeMarker.nif` marker, and `NPC COM` in `idlesitledge.hkx` | 0, and 8 |
| `CounterLeanMarker.nif` marker, and `NPC COM` in `idleleantable.hkx` | 32, and 69 |

Every seat clip puts the hips about 5 units above its marker, with the clip root on the
floor; a lean clip stands on the floor. So a seated body on the marker would float one seat
height above the chair. Dropping the marker's own z offset is OpenSky's reading of that
data; no source states the rule. `openskycli nif <mesh>` prints a mesh's markers.

The actor's entry side is the allowed side that faces where it stood. The idle runtime then
plays the entry idle that the `ActionActivate` tree picks for the marker
([idles](idle-runtime.md)), and the actor's scripts get `OnSit`. An NPC also
activates the furniture, so the furniture's scripts get `OnActivate`. [WARNING] In the game this was
not confirmed for an NPC seated by an [Activate procedure](activate-procedure.md); that path
did not reach the generic activation. At the Middle-low and Low process levels the game counts the
furniture and ends that procedure without the actor sitting at all
([activate procedure](activate-procedure.md#low-process-levels)). The player's own
activation already sends that event. When a package seats the AI-driven player, as in the
opening's walk to the chopping block, the package sends it instead. The block's script waits
for that event before the scene goes on.

The seated player's body root goes on the seat's root. In the game the eye is the first-person
skeleton's `Camera1st [Cam1]` node, posed by the seat clips
([camera on a vehicle](vehicle-camera.md#where-the-eye-is)). OpenSky puts the eye on the seat
idle's head bone, as on a [cart seat](vehicles.md). After the entry clip ends, the eye stays
where that clip left the head. The seat holds the player while no clip plays, because a
walking step there would drop the player and the graph would leave the seat state. On sitting
down, the first-person view turns the way the seat faces.

A move key or the jump key gets the player up. A package actor gets up when its package
ends. The actor then reads `GetSitting` 4, and the `ActionActivate` tree picks the exit idle,
such as `ExitChair`. Scripts get `OnGetUp`.

Clips carry no root motion; the project's [animation data](../formats/animation-data.md) does.
An entry clip ends on the seat, so the actor starts where its motion leads back from: 52
units left of a chair for `Chair_LeftEnter`. An exit clip starts on the seat and carries the
actor out: 52 units to the left for `Chair_LeftExit`. While the exit plays, the player's
input does nothing and an NPC's next package waits. When it ends, the actor stands where the
motion left it and faces its way. An exit clip without motion data leaves the actor
`FurnitureSeat.standDistance` (48 units) out on the entry side, or on the root for the up
side.

A sit package that starts while the actor already sits in furniture the package accepts ends
that step at once. The actor stays seated, with no stand-up, no new entry idle, and no event.
This holds on every package check, for a package from a scene action or an alias alike.
Furniture the new package does not accept makes the actor get up through its exit idle first,
then walk to the new seat. An actor that cannot play the exit, such as one with no 3D, goes
straight to the exit point. Nothing sends a seat idle again while the actor stays seated: when
an idle a script played ends, the behaviour graph goes back to the seat loop.
The behaviour graph events `idleChairGetUp`, `idleBedGetUp`, and `idleSleepGetUp` free the
furniture. The data files `meshes\responses\actorresponse.txt` and
`playercharacterresponse.txt` map them to the engine, matched without case
([actor response files](../formats/actor-responses.md)). The player's file
falls back to the actor's file for every other event. An NPC's chair exit acts only in sit states
1 to 4; the player's exit sets sit state 0 without a check. `idleChairSitting` enters sit state 3.

At Helgen the player stays in the chopping block through the whole Alduin reaction. The script
plays `IdleExecutionerAlduinReactionDeath`, and the graph stays in `Executionee_State` of
`mt_behavior.hkx` with `AOExecutioneeAlduinReaction.hkx` (11.667 s). That clip moves the root
about 187 units back and 13 to the side between 1.6 s and 4.7 s, with no turn. Its trigger
`IdleFurnitureExit` at 10.667 s takes the graph to `MT_State`, which raises `IdleChairGetUp` and
ends the furniture use.

Getting up places nothing. When the sit state goes back to 0, there is no exit point and no ground
search: the actor stays where the root motion left it, height included. From the next frame its
character controller moves it with gravity, so it falls onto whatever is below. So the 187 units
of the Helgen reaction move the player that far in its heading frame, through no collision.
OpenSky tells a script idle apart from the seat's own clip. It moves a seated actor by the root
motion of the script idle, keeps it seated, and stands it where that idle left it.

Sitting changes collision. It happens on sit state 1 or sleep state 5, or on a direct change from
0 to 3 or 7, and also when the controller is built while the actor already sits:

- the body ragdoll becomes keyframed;
- the body moves to collision layer 33 `BIPED_NO_CC`, in the seat's collision group;
- the character controller, when it is on layer 30 `CHARCONTROLLER`, gets a filter flag. What
  the flag lets through is not known.

The seat is the furniture the actor uses. Without one it is the reference `SetVehicle` gave the
actor, and without that the actor's mount. `SetVehicle` with a reference that is not an actor
also sets sit state 3 directly, so a cart rider goes from state 0 to 3 and gets the seated
collision. `SetVehicle` with an actor only stores the reference; that mounting a horse goes
through the same change is not confirmed. The collision group:

| The seat | The group |
| --- | --- |
| An actor, such as a horse | That actor's group |
| An object whose 3D has a fitting collision object, when one more condition on the sitting actor holds | The seat object's own group |
| Anything else | The sitting actor's own group |

Which condition on the sitting actor that is, is not known.

Getting up undoes each: the controller loses the flag, and the body goes back to layer 8
`BIPED`, or 33 for a race with `DATA` flag `0x40000`. The furniture marker's reservation is
released and the actor's furniture data is cleared. A high-process actor goes through the full
state change; a low-process actor goes through its movement controller.

OpenSky reads both response files and acts on their furniture lines. An entry whose graph sends
no sit event reads sit state 3 when its entry clip is over. OpenSky has no ragdoll body on a
living actor, so the seated collision is a state: while an actor sits or rides, the player's
controller pushes no loose object and is carried by none, and `state furniture` reports the
layer, the group, and the two switches. OpenSky reads the controller's flag as "collides with
nothing", and gives a seated actor the group of its furniture, else of its vehicle. OpenSky
starts an entry at sit state 2, so every change away from state 0 turns the seated collision on.

The execution at Helgen needs this. `MQ101Scene4` gives the prisoner
`MQ101PrisonerToChoppingBlock` from two actions in a row (phases 37 to 38, then 39 to 41), and
phase 42 waits for the prisoner to die while the chop plays on the block.

OpenSky keeps the seat of a package that ends while its actor sits. When the next package starts,
a sit or activate step that reserves that same seat skips its walk, and the actor stays seated.
Any other next package gets the actor up through its exit idle first. With no next package, the
actor gets up on the next package pass. [WARNING] Only a procedure that runs when the package
starts can keep the seat; a seat step later in the tree gets the actor up first.

A teleport or a cell change that takes the seated or rising player more than 256 units from
the seat, or unloads the furniture, also ends the seat, without an exit idle.

A bed that the player activates opens the rest menu instead ([sleep and wait](sleep-wait.md)),
and a crafting station opens its menu. A chair has a workbench field too, of type none, so it
is furniture.

The launcher's "Sit in furniture" switch turns the feature off. Then a chair does nothing, and
a Sit or Sleep package actor stands at its seat.

## The furniture graph

A furniture whose 3D has its own behaviour graph is linked under the graph of the actor that uses
it. The link starts on the same sit-state changes as the seated collision: to 1 or 5, or from 0
straight to 3 or 7. It ends when the sit state goes back to 0, so the furniture still hears the
whole exit. The link needs both graphs loaded at that moment; nothing tries again before the next
sit-state change. It is skipped when the furniture is an actor such as a mount.

While linked, the furniture graph hears every event the actor's graph raises (state events, clip
triggers, and annotations) and every event sent to the actor's graph, such as an idle. The actor's
graph handles each one first. The furniture graph acts only on names its own project declares;
other names are dropped. Events the furniture graph raises go to the furniture's own scripts and
sounds, not back to the actor. At the link, each variable the actor's graph shares is copied to
a furniture variable of the same name.

At Helgen, Alduin perches on `dunCGTowerHole01REF`, base `DragonTowerHole01`. Its graph starts in
`Closed`, and only `Open` leaves it: the outer machine goes `State00` to `State02`, the inner one
`Closed` to `Open`, the open clip plays, and the graph raises `Begin`. `Reset` goes back. The idle
`Dragon_AlduinTowerSmashBite` sends `PerchTowerAttackSmashBite` to the dragon, and its graph raises
`Open` as it enters the smash-bite state ([dragon flight](dragon-flight.md#the-behavior-graph)).
The falling pieces carry the wall's collision away, which opens the way to the inn roof
([object animation](object-animation.md#moving-collision)).

```mermaid
sequenceDiagram
    participant D as Alduin's graph
    participant W as Tower wall graph
    D->>W: link at the sit
    Note over D: idle PerchTowerAttackSmashBite
    D->>W: PerchTowerAttackSmashBite, not declared, dropped
    Note over D: enters ST_Perch_TowerAttack_SmashBite, raises Open
    D->>W: Open
    Note over W: Closed to Open, plays open.hkx, raises Begin
```

### Instant entry

The instant entry puts an actor straight into its furniture:

1. Reserve the marker and set the actor's quick flag.
2. Set sit state 1, or 5 for a bed, which links the furniture graph.
3. Send `ActionActivate` with the furniture as the target. The activate idle tree runs now, and
   `IsEnteringInteractionQuick` reads 1.
4. If the action succeeds, set sit state 3, or 7; if it fails, force the actor out with no exit
   clip. Then clear the flag.
5. With the furniture's 3D loaded, move the actor onto the marker with its heading at once.

The move needs high or middle-high processing. It takes the marker's x and y offsets with z set
to 0, through the furniture reference's position, rotation, and scale, so the actor stands at
the reference's own height. The heading is the reference's rotation plus the marker's heading. A
perch without 3D is not moved, and the entry still succeeds; other furniture without 3D fails. A
failed entry plays no exit clip: sit state 4, the exit as an instant action, then sit state 0,
with no recorded furniture and no reservation. The instant entry never sets the flying state.

The furniture must be neither disabled nor deleted, and be a perch, have its 3D, or be in an
attached cell.

A pose set-up pass runs the instant entry. It visits one actor and skips a dead, knocked-down, or
ragdolled one. When the running package is the stand-up or a land-at package and the actor is a
flyer with 3D, the pass first puts it in cruising flight. Then the Sit, Sleep, Sandbox, and
Patrol steps walk their furniture candidates, each in the actor's cell or worldspace. Ordinary
furniture with no 3D, in a cell that is not attached, is sat in directly (sit state 3). A perch
always goes on to the marker search, and a free marker gets the instant entry. The pass runs:

- once after the player goes through a load door into an interior, over every actor of the new
  cell: not the player, an actor in combat, a dead one, one with no AI or low processing, one
  whose package follows, accompanies, or escorts the player, or one with a reserved marker;
- when an actor's behaviour graph is built, unless that actor is in the player's cell or the
  door sweep will visit it;
- when a save finishes loading, for each loaded actor with 3D;
- when a flying actor's 3D is attached, while no save loads and its sit state is not 3 or 7.
  This step first sets sit state 0 and clears the movement path. After the pass, unless a
  take-off is under way, it sets flying state 2, puts `TweenPosition` and `TweenRotation` on the
  actor's own place and heading, sets `TweenEntryDirection` 0, and runs `ActionFlyStart`
  (`FlyStartCruise`), even when the pass has just seated the actor.

Nothing in the pass tests distance, the flying state, or whether the actor already travels to the
furniture. A flyer that heads for a perch never reserves a marker, so the door sweep always takes
it. A low-process activate step and the player's arrival by travel into furniture also use the
instant entry.
No Papyrus function and no console command sets the quick flag.

At Helgen, `DragonTowerAttack` (`GetIsID DragonTowerHole01` on the target) has only
`EnterTowerAttackInstant`, which needs `IsEnteringInteractionQuick` 1 and raises
`EnterPerchTowerAttackInstant`. So the tower wall is entered either by the perch's own landing,
`FlyStopPerchTowerAttack`, or by the instant entry. An ordinary activation of it finds no idle.

Stage 25 of `MQ101DragonAttack` disables Alduin and stage 50 enables him again, while his package
sits him at the tower hole. An Enable gives the actor a new AI process, marks it for the pose
set-up pass when its graph is built, moves it to its package's start location, and queues its
3D. For a flyer whose Sit package's first furniture is a perch, that location step puts it on
the perch with flying state 5. The pose set-up pass then seats Alduin by the instant entry, and
stage 40's `PlayIdle` of `PerchTowerAttackSmashBite` breaks the wall. The game seats him before
the 3D-attach step, as the wall opens in the game; when that step comes first, its cruising
would take him off the perch.

OpenSky passes each event that reaches an actor's effect graphs to the graph of the furniture
the actor uses, a seat or a perch, until it stands up.

OpenSky runs the instant entry only for a dragon: when it first appears among the loaded
flyers, out of the air, with a Sit package on a loaded perch. It puts the dragon on the perch's
marker with the marker's own height, and runs no cruising afterwards. The load-door sweep, the
save-load pass, the graph-build pass, and the low-process activate step do not run it.

## Record flags

The meanings come from the Creation Kit wiki page
<https://ck.uesp.net/wiki/Furniture>, and the bits from
[UESP "Skyrim Mod:Mod File Format/FURN"](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/FURN).
Counts are from the 400 uncompressed `FURN` records of `Skyrim.esm`.

| Flag | OpenSky |
| --- | --- |
| Header `0x20000000` Child Can Use | A child actor (race flag) takes only furniture with it |
| Header `0x10000000` Must Exit To Talk | A seated NPC stands up when the player starts dialogue with it. Always paired with `MNAM` `0x08000000` |
| `MNAM` `0x04000000` Is Perch | A flyer, an actor whose race has the Flies flag, flies to it and never walks. The instant entry needs no 3D for it. A perch with its own graph reacts to the dragon's events, such as the Helgen tower wall |
| `MNAM` `0x02000000` | The player cannot activate it |
| `FNAM` `0x02` Ignored By Sandbox | A sandbox does not choose the furniture ([sandbox](sandbox.md)) |
| `NAM1` Associated Spell | Added to the actor when it sits, removed when it gets up. No vanilla record has one |

`MNAM` `0x40000000`, `0x80000000`, and `0x10000000` are the furniture's animation type: sit 1, lie
down 2, and lean 4, in that order of test. `IsFurnitureAnimType` and `IsInFurnitureState` read it
from the furniture an actor recorded, not from a marker. `FNPR` lists each marker's animation type and entry points; on
the meshes checked it repeats the mesh marker (`WoodenBarStool`: sit, behind), and OpenSky
reads the mesh.

## Papyrus

| Native | OpenSky |
| --- | --- |
| `ObjectReference.IsFurnitureInUse(abIgnoreReserved)` | True when an actor holds any marker. With `abIgnoreReserved`, only an actor that sits counts |
| `ObjectReference.IsFurnitureMarkerInUse(aiMarker, abIgnoreReserved)` | The same for one marker |
| `Game.SetSittingRotation(afValue)` | Turns the seated player's first-person view `afValue` degrees from the seat's facing; negative looks left. The limit either way is the global `SittingAngleLimit` in radians when it is above 0, and 90 degrees otherwise; both cart rides set 150 degrees. A cart seat works the same way. It lasts until the player stands up |

The signatures and meanings come from the Creation Kit wiki pages of the same names, for
example <https://ck.uesp.net/wiki/IsFurnitureInUse_-_ObjectReference>. The wiki says
`SetSittingRotation` does nothing in third person; OpenSky follows that. The game keeps the value
as the view's yaw offset from the seat, clamps it to that limit every frame, and sets it to 0 when
the player is not sitting. Look input adds 0.1 times the frame's horizontal look input to the same
offset, which then holds. While a script has the looking control off, the offset runs back to 0 at
2 radians a second ([camera on a vehicle](vehicle-camera.md#looking-around-while-seated)).

## Checking it in the game

`openskycli game debug sit [<ref>] [--furniture <ref>]` seats the player or an NPC in the
given furniture, or in the nearest loaded one with a free seat. `debug stand [<ref>]` gets it
up. `state furniture [<ref>]` reads an actor's sit state, seat, entry side, and position, or
a piece of furniture's markers with their point, root, and holder.
