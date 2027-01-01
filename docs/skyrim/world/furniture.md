---
type: Game Behaviour
title: Furniture
description: How the player and package actors sit in chairs and lie in beds - the seats a FURN reference
  has, how a walk arrives at a seat, standing up, and the furniture natives.
tags: [engine, furniture, packages, papyrus]
---

# Furniture

A piece of furniture is a `FURN` reference. An actor uses one of its seats: it sits on a
chair, lies in a bed, or leans on a wall. The player uses a chair by activating it. A Sit or
Sleep package uses its target the same way.

## Seats

A furniture mesh marks each seat with its `BSFurnitureMarkerNode` block
([NIF](../formats/nif.md#bsfurnituremarkernode)). Each marker gives a position, a heading, an
animation type (1 sit, 2 sleep, 4 lean), and the sides an actor may enter from (1 front, 2 behind, 4
right, 8 left, 16 up). The `FURN` record changes the markers:

| Field | Meaning |
| --- | --- |
| `MNAM` bits 0 to 23 | The markers the record uses. A marker whose bit is clear is no seat |
| `ENAM` | A marker index; the `NAM0` and `FNMK` after it belong to that marker |
| `NAM0` | Entry sides the record turns off for the marker (the second `uint16`) |
| `FNMK` | A keyword. Only an actor whose base `NPC_` has it (`KWDA`) may use the seat |

`MNAM` matters for double beds. `CommonBedDouble01L` (`000F5101`) has `MNAM` `0x88000001` and
`CommonBedDouble01R` (`000F5102`) has `0x88000002`: both use the double bed mesh, and each record
turns on one side. In `Skyrim.esm`, of the 400 uncompressed `FURN` records, 18 two-marker
records turn on only one marker. `NAM0` is rare. `ExecutionerChoppingBlock` (`0002E8EB`) turns off
the right side of marker 0.

Example: `ExecutionerChoppingBlock` has three markers. Marker 0 has the keyword
`isExecutioner` and marker 2 `isExecutionerGuard`; marker 1 has none.

## Arriving at the seat

In the game, a walk counts as arrived by the kind of goal it walks to. A flyer at a perch never
arrives this way: it is seated only by a perch landing or the instant entry
([dragon flight](dragon-flight.md#the-flight-path)).

- A furniture reference: the arrival radius is the larger of the game's furniture radius (150
  units) and the radius the walk asks for.
- An X marker or a heading marker: the larger of the marker radius, 50 units, and the radius the
  walk asks for. A heading marker allows 5 degrees of facing. An idle marker as the place of a
  package also allows 5 degrees, and in a UseIdleMarker procedure 1 degree.
- Any other reference: the larger of 100 units and the radius the walk asks for. The 100 is the
  program's default of `fAIDistanceRadiusMinLocation`; no installed plugin sets it. A walk that asks
  for a heading allows 5 degrees (`fDefaultAngleTolerance`), and 1 degree in combat.
- These are the radii of the place itself, for every procedure that uses such a place
  ([Travel arrival](../ai/package-schedules.md#travel-arrival)). A plain X marker, furniture as the
  goal of a Travel, and any other reference ask for no turn at the end.
- The radius is measured on the ground plane only. Arrival also needs the height difference to
  be at most the larger of `fAIMinLocationHeight` (100 units) and the radius the walk asks for.
- A walk to a furniture entry point asks to end facing the heading of that [entry
  point](#the-entry-point). The allowed difference is the game's furniture angle, 10 degrees. The
  entry clip starts when that walk is complete. There is no time limit on the turn, and the actor
  does not give up.

The entry point and the entry idle are chosen when the path to the furniture is made:

1. The game takes the entry points whose entry idle passes its conditions, and of those the one
   nearest to the actor. Entry points that another actor holds are left out first.
2. It keeps that entry point and its idle, and asks for the [clip
   set](../animation/clip-loading.md#events-that-wait) of the idle.
3. On arrival the actor plays the kept idle. The conditions are not tested again. The game does test
   whether another actor holds the place; then the actor does not sit.

Only a new plan of the walk, such as after the target moved, chooses again.

How the actor gets onto the seat:

- An NPC is not moved by hand. It gets a path to the entry point with a radius of 50 units, the
  entry point's heading as the end heading, and 10 degrees allowed. The movement system turns it
  there: a [Path End idle](../ai/path-animations.md#animation-at-the-end-of-a-path) first, and
  without one the [normal turn](../ai/path-animations.md#the-normal-turn). A walking NPC goes on
  toward the exact point. It [has arrived](../ai/path-animations.md#animation-at-the-end-of-a-path)
  at the point, or when it is slower than 5 units a second inside the 50 units, also when something
  blocks it there. The entry clip then starts where the NPC stands. The game [corrects
  it](../ai/path-animations.md#how-the-clip-moves-the-actor), so that it ends on the seated pose.
  The place correction is the entry point minus the NPC's place, and the turn correction is the
  entry point's heading minus the NPC's heading. Without motion data the NPC is put on the entry
  point just before the idle.
- The player's movement is stopped, and the player is placed exactly on the entry point with the
  heading of the entry point.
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
    T -- no --> Turn[Turn toward the entry point's heading] --> T
    T -- yes --> Clip[Play the entry clip]
```

Example: a guest walks to a counter lean, stops 6 units from its marker, and turns with an
animation. The entry clip then slides the guest to within 0.1 units of the marker.

Example: an NPC stands 40 units to the side of the left entry point of a chair. The clip lasts 1.77
s, so the correction runs for 1.67 s. The NPC has slid 6 units after 0.42 s, 20 after 0.83 s, and 40
after 1.67 s. There is no jump.

### The entry point

The entry point comes from the entry clip, run backwards from the seated pose:

1. The seated pose is the marker's x and y at the height of the furniture's origin, with the
   marker's heading, placed in the world with the furniture.
2. The heading at the entry point is the seated heading minus the clip's turn.
3. The entry point is the seated place minus the clip's travel in that heading. The travel is first
   multiplied by the actor's scale.

This is done for the idle of each side that the model's entry flags and the `FURN` record allow. The
point nearest to the actor in 3D wins. The vanilla values for an actor of scale 1:

| Furniture | Entry | Distance from the marker | Heading at the entry point |
| --- | --- | --- | --- |
| Chair | front | 63.5 | 180° from the seated heading |
| Chair | left or right | 52.1 | 90° from it, toward the seat |
| Jarl's chair | front | 40.0 | 180° from it |
| Bed | left / right | 74.9 / 77.2 | 90° from it, toward the bed |
| Bed roll | left / right / front | 53.0 / 50.0 / 114.0 | 90° / 90° / 180° |
| Rail lean | behind | 48.5 | the marker's |
| Table lean, and most workbenches | | 0 | the marker's |
| Sharpening wheel | | 1.3, in front | the marker's |

Example: the marker of `CommonChair01` is at (0, 0, 34) with heading 0, so the seated actor faces
+y. The left clip goes 52.09 forward and turns 90° left. So the left entry point is (−52.09, 0, 0)
with heading 90°, the right one (52.09, 0, 0) with heading 270°, and the front one (0, 63.51, 0)
with heading 180°.

## Sitting down and standing up

The marker itself sits on the seat, but the furniture clips put the root on the floor:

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

Every seat clip puts the hips about 5 units above its marker, with the clip root on the floor; a
lean clip stands on the floor. So a seated body on the marker would float one seat height above the
chair.

An actor's scripts get `OnSit`. An NPC also
activates the furniture, so the furniture's scripts get `OnActivate`. [WARNING] In the game this was
not confirmed for an NPC seated by an [Activate procedure](../ai/activate-procedure.md); that path
did not reach the generic activation. At the Middle-low and Low process levels the game counts the
furniture and ends that procedure without the actor sitting at all
([activate procedure](../ai/activate-procedure.md#low-process-levels)).

In the game the seated player's eye is the first-person
skeleton's `Camera1st [Cam1]` node, posed by the seat clips
([camera on a vehicle](../camera/vehicle-camera.md#where-the-eye-is)).

### Getting up

A move key or the jump key gets the player up. A package actor gets up when its package
ends. The actor then reads `GetSitting` 4, and the `ActionActivate` tree picks the exit idle,
such as `ExitChair`. Scripts get `OnGetUp`.

Clips carry no root motion; the game's [animation data](../formats/animation-data.md) does. An entry
clip ends on the seat, so the actor starts where its motion leads back from: 52 units left of a
chair for `Chair_LeftEnter`. An exit clip starts on the seat and carries the actor out: 52 units to
the left for `Chair_LeftExit`. While the exit plays, the player's input does nothing and an NPC's
next package waits. When it ends, the actor stands where the motion left it and faces its way. An
exit clip without motion data leaves the actor on the entry side, or on the root for the up side.

The behaviour graph events `idleChairGetUp`, `idleBedGetUp`, and `idleSleepGetUp` free the
furniture. The data files `meshes\responses\actorresponse.txt` and
`playercharacterresponse.txt` map them to the game, matched without case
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

### A hit on a seated actor

A hit makes its victim leave the furniture in every sit or bed state but 0, the player too. A victim
that already gets off picks its exit again. It does nothing to a dead actor, to one in the two knock
states, to a riding player, to a mount through its rider, or after a forgiven hit by a friend.

The sit state becomes 4, or 8 for a bed. The game sets the
[quick mark](../scripting/condition-functions-states.md#quick-and-instant-exits), picks once under
`ActionActivate` with the furniture as the Target, sends the event, and clears the mark. The first
passing idle wins. The first four children of `ExitChair` are the quick exits of a plain human
chair. Furniture without a quick exit gives its normal one, such as `IdleStoolBackExit`. Wolves and
dogs have only `returnToDefault`.

### Without a usable exit

An exit has failed when no exit idle passes, or when the behaviour graph refuses the event.

| The actor gets off because | What happens after a failed exit |
| --- | --- |
| Its package ends | It is taken off at once, in the same step |
| It was hit | It keeps sit state 4 or 8, its furniture, and its seated pose [likely]. The [time limit](#stuck-on-the-way-on-or-off) ends it. A second hit picks again, but does not restart the time |

"Taken off at once" sets sit state 4 or 8 and picks once more with `IsExitingInstant` 1. The actor is
moved in one step by the full motion of the idle it picks, and keeps its heading. There is no ground
search. The exit idles of chairs and beds need sit state 3 or 4, so an actor that was still getting
on does not move. An actor without a loaded animation graph is not moved either. Then the sit state
is 0 and the seat is free, but it stays reserved for an NPC for 5 s.

Sitting changes collision. It happens on sit state 1 or sleep state 5, or on a direct change from
0 to 3 or 7, and also when the controller is built while the actor already sits:

- the body ragdoll becomes keyframed;
- the body moves to collision layer 33 `BIPED_NO_CC`, in the seat's collision group;
- the character controller, when it is on layer 30 `CHARCONTROLLER`, gets a filter flag. Of the
  objects with a collision group of their own, it then meets only those on trigger layers, such as
  triggers, actor zones, and gas traps. It meets no other controller, the player's included, no
  grouped furniture, and no grouped moving object. An object without a group still gets through.
  Which pieces of ground have none is not known.

| The body meets | Standing | Seated |
| --- | --- | --- |
| Ground, walls, trees, water, traps, triggers | Yes | No |
| Other actors' controllers | No, the controllers meet each other | Yes |
| Arrows, weapons, clutter, props | No, that is the controller's work | Yes |
| Spells and cone attacks | Yes | Yes |

So a player who walks into a seated NPC is stopped by its body. Arrows and thrown objects hit the
real pose of the body and not an upright capsule. Two controllers most likely no longer push each
other when one of the actors sits. The body followed the animation before the actor sat too, so that
does not change.

The seat is the furniture the actor uses. Without one it is the reference `SetVehicle` gave the
actor, and without that the actor's mount. `SetVehicle` with a reference that is not an actor
also sets sit state 3 directly, so a cart rider goes from state 0 to 3 and gets the seated
collision. `SetVehicle` with an actor only stores the reference; that mounting a horse goes
through the same change is not confirmed. The collision group:

| The seat | The group |
| --- | --- |
| An actor, such as a horse | That actor's group |
| The object that `SetVehicle` gave the actor, while it exists and its 3D has a fitting collision object | The seat object's own group |
| Anything else, such as ordinary furniture | The sitting actor's own group |

Getting up undoes each: the controller loses the flag, and the body goes back to layer 8
`BIPED`, or 33 for a race with `DATA` flag `0x40000`. The furniture marker's reservation is
released and the actor's furniture data is cleared. A high-process actor goes through the full
state change; a low-process actor goes through its movement controller.

The execution at Helgen needs this. `MQ101Scene4` gives the prisoner
`MQ101PrisonerToChoppingBlock` from two actions in a row (phases 37 to 38, then 39 to 41), and
phase 42 waits for the prisoner to die while the chop plays on the block.

### Stuck on the way on or off

| Actor | Time | What happens then |
| --- | --- | --- |
| NPC or player, on a seat or a bed | 15 real seconds, counted again from each change to "getting on" or "getting off". The loading of the enter clip counts too | It is taken off at once |
| Player whose entry, or whose exit, has not begun | 3 s, but not on a flying mount | It is taken off at once, and the controls come back |

Both times are fixed. The time runs while the actor gets its updates, at the two highest
[process levels](../ai/ai-process-levels.md). A drop from the highest level on the way on or off
takes the actor off at once.

- When the behaviour graph refuses the entry event, the event is not sent again. If the enter clip
  was ready, the sit state is 1 and no time runs for an NPC. An order to get up, a hit, a drop to a
  lower level, or a reset of its AI frees it. If the clip was still loading, the sit state is 2
  already, and the 15 s end it.
- When no enter idle passes its conditions, the actor walks to the furniture, stands near it, and
  looks for an entry again at each update. That is no failure.
- After a [failed exit](#without-a-usable-exit) only an actor that was hit waits for the 15 s.
- When the graph refuses an instant entry, the actor is forced off.
- **After a hanging entry** the actor stays where it stands. An NPC keeps the seat for 5 s. Its Sit,
  Sleep, or Sandbox step tries the same seat again at the next update, with no limit on the number
  of tries. The seat gets no mark as unusable, for this actor or for another one.
- **Wait and sleep.** A seated NPC near the player runs no package, stays seated, and its time
  stands still. At the end it picks its package again, but it is not placed, so the player first
  sees it on its seat. At its next update it gets up with its exit clip, unless the new package
  keeps it there. Without a usable exit it is off at once. An actor that only then comes near the
  player has no seat.
- **Fast travel**, `MoveTo`, and every other cell change take the player off at once, with no clip.

### Killed on a seat

No exit idle plays, for the player and for NPCs. In one step the seat's marker is free, the death
idle is tried, the dying event is sent, the sit state becomes 0 with `OnGetUp`, and the normal
collision is back. The ragdoll starts at once, or at the end of the death clip. Only the bleed-out
of an essential NPC uses the instant exit.

A bed that the player activates opens the rest menu instead ([sleep and wait](sleep-wait.md)),
and a crafting station opens its menu. A chair has a workbench field too, of type none, so it
is furniture.

## The furniture graph

A furniture whose 3D has its own behaviour graph is linked under the graph of the actor that uses
it. The link starts on the same sit-state changes as the seated collision: to 1 or 5, or from 0
straight to 3 or 7. In an instant entry this is before the entry event reaches the actor's graph. It
ends when the sit state goes back to 0, so the furniture still hears the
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
([object animation](../animation/object-animation.md#moving-collision)).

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

## Record flags

Counts are from the 400 uncompressed `FURN` records of `Skyrim.esm`.

| Flag | Effect |
| --- | --- |
| Header `0x20000000` Child Can Use | A child actor (race flag) takes only furniture with it |
| Header `0x10000000` Must Exit To Talk | A seated NPC stands up when the player starts dialogue with it. Always paired with `MNAM` `0x08000000` |
| `MNAM` `0x04000000` Is Perch | A flyer, an actor whose race has the Flies flag, flies to it and never walks. The instant entry needs no 3D for it. A perch with its own graph reacts to the dragon's events, such as the Helgen tower wall |
| `MNAM` `0x02000000` | An actor in it is no crosshair target; the furniture itself still works ([hidden sitters](#hidden-sitters)) |
| `FNAM` `0x02` Ignored By Sandbox | A sandbox does not choose the furniture ([sandbox](../ai/sandbox.md)) |
| `NAM1` Associated Spell | Added to the actor when it sits, removed when it gets up. No vanilla record has one |

`MNAM` `0x40000000`, `0x80000000`, and `0x10000000` are the furniture's animation type: sit 1, lie
down 2, and lean 4, in that order of test. `IsFurnitureAnimType` and `IsInFurnitureState` read it
from the furniture an actor recorded, not from a marker. `FNPR` lists each marker's animation type
and entry points; on the meshes checked it repeats the mesh marker (`WoodenBarStool`: sit, behind).

### Hidden sitters

With `MNAM` `0x02000000`, an actor that sits or sleeps in the furniture gives the player no name,
prompt, talk, or pickpocket. Getting in and getting up count too. The furniture itself is not
blocked: with collision and a name it shows its prompt and works, and nothing behind it is picked.
After the refused actor, only the near-miss test can give another object
([picking a target](interaction.md#picking-a-target)). NPCs never read the flag. Of the 515
installed `FURN` records, only `DragonPriestCoffinMarker` and `DLC2TentacleWordBurnMarker` have it.
Example: a dragon priest that lies in its coffin shows no name until it has got up.

## Papyrus

| Native | Meaning |
| --- | --- |
| `ObjectReference.IsFurnitureInUse(abIgnoreReserved)` | True when an actor holds any marker. With `abIgnoreReserved`, only an actor that sits counts |
| `ObjectReference.IsFurnitureMarkerInUse(aiMarker, abIgnoreReserved)` | The same for one marker |
| `Game.SetSittingRotation(afValue)` | Turns the seated player's first-person view `afValue` degrees from the seat's facing; negative looks left. The limit either way is the global `SittingAngleLimit` in radians when it is above 0, and 90 degrees otherwise; both cart rides set 150 degrees. A cart seat works the same way. It lasts until the player stands up |

`SetSittingRotation` keeps its value
as the view's yaw offset from the seat, clamps it to that limit every frame, and sets it to 0 when
the player is not sitting. Look input adds 0.1 times the frame's horizontal look input to the same
offset, which then holds. While a script has the looking control off, the offset runs back to 0 at
2 radians a second ([camera on a vehicle](../camera/vehicle-camera.md#looking-around-while-seated)).
