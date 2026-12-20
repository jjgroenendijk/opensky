---
type: Subsystem
title: Actor package schedules
description: How an actor's AI package is picked from its ordered stack, when it is picked
  again, how its procedure tree and procedure machines run, and what is not done yet.
tags: [engine, ai, actors, packages, schedules, navigation]
---

# Actor package schedules

An AI package tells an actor what to do at a time of day, such as "sleep at home from 22:00".
This page explains how OpenSky picks the current package for each loaded actor. The record is
on the [packages](../formats/packages.md) page.

## Guard

The Guard procedure reads RestrictedArea, SuspiciousOf, WarnOnlyRadius, and
ImmediateAttackRadius, in that order (<https://ck.uesp.net/wiki/Guard_(Procedure)>). Both
radii are measured from the edge of the area. OpenSky guards only against the player:
SuspiciousOf is usually `PlayerFaction`, which names no single reference.

- Inside the immediate attack radius, the guard starts combat at once.
- Inside the warn radius, it draws its weapon (graph event `WeapEquip`) and says a `TRES`
  trespass line. It warns again every `fAITrespassWarningTimer` seconds (5), and attacks after
  `iGuardWarnings` warnings (2). Both come from the install. The CK wiki pages
  "FAITrespassWarningTimer" and "IGuardWarnings" give both uses.
- When the intruder leaves the warn radius, the count goes back to 0 and the guard sheathes
  (`Unequip`). Both event names were read from the human graph of the install.

`GetTrespassWarningLevel` reads the guard's count, including the warning being spoken. The
wiki names no exceptions OpenSky checks yet: owners, allies, and friends are warned too.
The graph event names are the vanilla ones as far as known; they are not in an open spec.

## Package lists

The AI Packages tab has more lists than the stack (<https://ck.uesp.net/wiki/AI_Packages_Tab>).
Each is a `FLST` of packages, read through the template chain with the same flag as the stack:
`DPLT` default, `SPOR` spectator, `OCOR` observe dead body, `GWOR` guard warn, `ECOR` combat.

The actor picks from the first list that gives a valid package:

1. A scene's packages, and nothing else while a scene holds the actor.
2. The script package, which `AddScriptPackage` gives (<https://ck.uesp.net/wiki/AddScriptPackage>).
   It needs no schedule or condition. Without "Must Complete" it goes at the next pick after it
   started; with it, it goes when its tree ends.
3. The override list of the situation the actor is in.
4. The quest alias packages, then the actor's own stack.
5. The default list.

The situations are code-driven behaviours. The wiki names them but not their ranges, so the
ranges are OpenSky's:

| Situation | When |
| --- | --- |
| Combat | The actor is engaged, or runs its combat override package and is still hostile |
| Spectator | Another actor fights within 2,048 units, and this one does not. It keeps watching for `fAISpectatorRememberThreatTimer` (5 s) after the fight ends |
| Observe dead body | A dead actor lies within 1,024 units |
| Guard warn | Its Guard procedure has warned, until the warn package's tree ends |

A combat override package runs in place of combat. When the actor is given a package whose
interrupt override (`PKDT` offset 5) is 4, combat, the game sets Ignore Combat
on the package's running copy. If the actor is not in combat, its AI updates, and a drawn weapon
is sheathed under weapons unequipped. So the combat loop treats the actor as one whose package
ignores combat. Only actors with an override list are checked, so the scan is
cheap in a crowd.

## Picking a package

An actor's packages come from its `PKID` list. The list follows the template chain only when the
AI packages template flag is set (see [actor records](actor-resolution.md#template-chain)).
A local empty list stays empty when the flag is clear.

OpenSky walks the list in record order. It picks the first package whose `PSDT` schedule matches
the time and whose conditions are true.

A package can have a template chain. The package itself still owns the schedule and conditions.
The last template in the chain gives the procedure kind. A missing package is skipped while
picking. A missing template or a loop in the chain is an error.

## When to pick again

The game does not pick every frame. A loaded actor near the player picks again:

- 15 real seconds after its last pick (`fEvaluatePackageTimer`), which is 5 game minutes at the
  default timescale of 20;
- when the whole game hour changes, either way, or when a wait jumps the game time;
- on its next AI update after a script `EvaluatePackage`, or after its alias is cleared or filled.
  `EvaluatePackage` does nothing on a disabled or deleted reference or a dead actor; otherwise it
  also moves the stored hour back by 1, so the hour check fires too;
- when its package's tree ends, or when it has no package.

The 15 s count drops by real frame seconds in the actor's AI update. Every pick, for any reason,
sets it back to exactly 15 s and stores the whole game hour; there is no random part and no offset
per actor. The hour check compares that stored hour with the current whole hour.

A quest stage change asks no actor to pick, so an actor whose package reads the stage waits for its
next pick. An actor with less AI processing does not count the 15 s; one at the lowest level picks
only on an hour change, with no package, or when asked. Whether a scene phase change makes the
scene's actors pick is not known. A dead or dying actor does not pick.
Inside a package, the procedure tree checks its branch conditions again every 3 real seconds.

OpenSky picks a loaded actor 15 real seconds after its last pick, at the exact start or end of a
daily schedule, and when the clock moves back. An actor away from the player picks every 15 game
minutes. [WARNING] OpenSky does not pick at each hour change. A callback fires only when the
picked package changes.

Two package flags change the pick. Source: <https://ck.uesp.net/wiki/Package_Flags>.

- Must Complete: the package stays picked until its procedure tree ends, whatever the
  schedule and conditions say. A package with a duration is also let go when its duration ends.
  A scene package still takes over. A tree that never ends, such as a sandbox, keeps a package
  without a duration for good. The 15 s pick timer does not let it go either while its tree is not
  done. This holds for a quest alias package too.
- Once Per Day: the game records the game day on which the package ran, and does not pick it
  again on that day. A package without a duration has run when its procedure completes. A
  package with a duration has run when its time is over. The day changes at midnight, so a
  package that ran at 23:00 can be picked again one hour later.
- Continue if the player is near (`0x200`): it acts only together with offers services (`0x1`),
  in a cell the actor owns ([package flags](../formats/packages.md#flags)).

## Procedure machines

A procedure machine is a small state machine for one procedure. It sends commands to movement
and animation, and asks the world for every other act (`PackageAction`). It does not own any of
these systems. The parameter order of each procedure is the one on its Creation Kit wiki page,
for example <https://ck.uesp.net/wiki/Find_(Procedure)>. It was checked against the `BNAM`
input names of the vanilla templates.

| Procedure | Behavior |
| --- | --- |
| Travel, FollowTo | Move to the target, then finish |
| Patrol | Move to the start marker, then along its linked references, then finish. With static pathing, one path from where the actor stands, with no navmesh leg |
| Orbit | Walk eight points round a circle between the two radii, as a patrol |
| Hover | Move to the place, raised by the height input, then finish |
| Wander | Pick seeded random points in a radius, wait 1 second, repeat |
| Sandbox | Timed activities in the place, and meals ([sandbox](sandbox.md)) |
| Sleep | Move to the target, then ask for a sleep loop |
| Eat | Move to the target, then ask for an eat loop |
| Sit | Move to a free seat of the target furniture, then sit; done when seated |
| UseIdleMarker | Move to the marker, then finish; the idle marker plays as in sandbox |
| Wait | Stay in place; with a time input, finish after it |
| HoldPosition, KeepAnEyeOn, FlightGrab | Move to the place, then stay there |
| Guard | Hold the place; warn an intruder, then attack (see below) |
| LockDoors, UnlockDoors | Lock or unlock the load doors in the place that the actor owns |
| Find | Look for matching references in the place; look again every 2 seconds |
| Acquire | Walk to the item, pick it up; try the next item of the list when one fails |
| Activate | Walk to the target, then activate it, as often as "Number to Activate" says ([activate procedure](activate-procedure.md)) |
| Say | Speak one line of the topic, and finish when the line ends |
| ForceGreet | Wait for the player in the trigger place, walk up, open the conversation |
| DialogueActivate | Walk to the place. With the player as target, open the conversation; with an NPC, send `ADIA` and wait up to 20 s for a quest to answer, as in [random conversations](random-conversations.md#the-dialogueactivate-procedure) |
| Follow | Walk to the target each time it is out of range; sprint or sneak with it |
| Escort | Walk to the place; stop while the escorted actor is too far behind |
| Flee | Run to the place, or straight away from the threat until far enough |
| UseWeapon | Walk to the place, then start combat with the target |
| UseMagic | Walk to the place, then cast the spell |
| Shout | Without Just Headtrack, get up from a seat, walk to the place, and turn the body to the target within 5°; with it, stay seated and only turn the head; it is ready at once. Then cast the highest word slot that has a word and a spell ([an NPC shout](shouts.md#an-npc-shout)) |

Where OpenSky differs from the game:

- ForceGreet opens the normal greeting. The package's own topic is not forced yet.
- UseWeapon can attack only by starting real combat, so it acts only when its
  "Allow Combat Start" input is true. Otherwise it fails.
- HoldPosition, KeepAnEyeOn, and FlightGrab hold the place. They do not look at the target
  or carry anyone.
- A follower sneaks while its target sneaks. It sprints while the target sprints, or while it
  is more than 300 units behind (`fFollowStartSprintDistance`,
  <https://ck.uesp.net/wiki/Follow_(Procedure)>). Only the player's gait is known, so a
  follower of an NPC sprints only to catch up.
- Followers of one leader keep `fFollowSpaceBetweenFollowers` (192 units) apart: a follower's goal
  moves away from each other follower that stands closer. A running follower slows on its last
  leg, down to `fFollowRunMinSlowdownMultiplier` (0.75) of its running speed. The CK wiki table
  names both settings with no use, so both uses are OpenSky's reading.
- A bumped actor leaves its package for a short time ([bump reactions](bump-reactions.md)).
- Find sees only references that are loaded now.
- Find selects by object type with the `PTDA` object type codes. Their names are not in an
  open spec. OpenSky reads them from how the vanilla templates use them: 10 furniture,
  11 weapon, 15 food, 26 bed, 27 chair. This is an inference, not a confirmed table.

A patrol whose "Static Pathing?" input is true does not use the navmesh. It walks one smoothed
path through all its markers, with full collision and no stuck or blocked rules
([static-pathing patrols](static-pathing-patrols.md)). That input is the last of the Patrol
procedure's six inputs, by the `BNAM` names in the vanilla `PatrolStaticPathing` template.

A package whose "Ride Horse if possible?" input is true rides the actor's horse, when the actor
has one ([vehicles](vehicles.md#riders)). The horse then walks the package, and its
arrivals move the rider's package on. The Travel and Patrol templates both have this input. It is
found by its `BNAM` name in the template, because its index differs: 2 in Travel (`00016FAA`), 6
in Patrol (`00017723`) and in `PatrolStaticPathing` (`0001722F`, the cart horses' template),
read on the install. A package without the input, or with it false, takes
the rider off, and the horse stops where it is. In the opening, the riders wait on their horses
with a travel package (`MQ101TulliusHoldPosition`) before their patrols start.

A walk over an exterior cell whose terrain is not loaded slides along its path line instead of
falling. Without this, an actor ahead of the loaded area falls through the world.

A movement failure ends a walking machine as failed. An unsupported procedure also fails, on
purpose.
Random points are even over the area (the radius is `sqrt` of a random number), and use the same
seeded generator as conditions.

## Procedure tree

A template's branches form a tree ([packages](../formats/packages.md#procedure-tree)). OpenSky
rebuilds it from the flat list and runs it. The branch rules come from the Creation Kit wiki
page <https://ck.uesp.net/wiki/Category:Package_Templates>:

- Sequence runs its children in order. It fails when a child fails.
- Stacked runs the first child whose conditions are true.
- Random runs one child with true conditions, picked with the package's seeded generator.
- Simultaneous runs all its children at once. It ends when any child succeeds. A failed
  child stops alone, and the branch fails only when every child failed.
- A branch whose `PRCB` repeat flag is set starts again when it succeeds.
- A procedure with `FNAM` set ends the whole package when it succeeds.

A repeating tree can restart in the same frame when its act ends at once, such as a
LockDoors that the world finishes in one call. Each restart reaches the next act, so the
tree would never give the frame back. OpenSky lets one actor go 20 steps deep in one call, the
game's limit per update ([Travel arrival](#travel-arrival)).
A result that comes back deeper waits, and it reaches its procedure on the actor's next tick.

Each procedure reads its parameters through its `PKC2` indexes. A Find writes what it found
into its third parameter, an object list. A later procedure that names the same input, such
as an Acquire, takes that list as its targets. A package with no branch list runs its own
procedure, with its first location and its first target as inputs.

Several procedures can run at once, but only one walks: the last one that asked for a move.
A seated Sit counts as success when it has `FNAM`, so the vanilla `SitTarget` tree is
done once the actor sits. It also counts when a later step of its Sequence waits on it:
`dunCGAlduinPerchShoutTemplate` is Sequence[Sit, Shout], and the dragon shouts from the
perch. Otherwise a Sit never ends ([Creation Kit wiki](https://ck.uesp.net/wiki/Sit_(Procedure))).

## Furniture

A Sit package walks to a seat of its target furniture and sits there. A Sleep package does the
same with a bed's sleep marker. A template whose procedure tree holds "Sit" is a sit package, even
when the tree also holds "Wait", because the vanilla `SitTarget` tree is
Sequence[Sit, Simultaneous[Sit, Wait]]. An Activate procedure with a furniture target also seats the
actor, and ends once the actor sits, as in the opening's `ActivateSpecialFurniture` packages
([activate procedure](activate-procedure.md#at-the-target)). Which seat the actor takes,
and what sitting does, is in [furniture](furniture.md).

## In a session

On each world tick, the app adds actors that came into range and removes those that left. New
actors are picked against the live clock, quest and actor state, and enable state.

Every simulated actor runs the procedure tree of its current package, whether the actor's own
schedule picked it or a scene or alias holds it. When the pick changes, the old tree stops: its
change fragment runs, a walk it started stops, and the new tree starts with its begin fragment.
A scene or alias package wins over the schedule while it holds the actor. When it lets go, the
schedule picks again and the new tree starts from its root.

The actor's own tree waits, and a new one starts after the wait:

- while a conversation or an arrest holds the actor,
- while the actor fights. In combat a combat package normally replaces the chosen package. A
  package with the Ignore Combat flag is kept instead, so its tree runs on. An actor with combat
  AI keeps its combat state, but its combat behaviour is suspended while the package runs, and
  restarts as `Combat` or `LowCombat` once a package without the flag runs. A combat override
  package gets the flag on its running copy, as above,
- while the actor is dead, for good,
- while the actor is a horse that walks its rider's package.

A sandbox procedure does not walk while the idle runtime has sent the actor to an idle marker
([idles](idle-runtime.md#marker-claim)). Its walk counts as done, so it waits and asks
again, and the marker's idles play.

A walk that gave up fails its tree, except a patrol's ([blocked](navigation.md#blocked-walks)).
After 10 s the tree starts again from its root, so the actor tries the walk again. How long
the game waits was not found, so the 10 s are OpenSky's own.

Not done yet:

- Aliases and linked references as package locations. They are decoded, but need their quest
  and reference runtime first. A patrol start already resolves both.

A condition OpenSky cannot answer is false, with a reason. So an actor whose package depends on
such a condition will not pick it. Example: Heimskr's jail package before the siege of Whiterun.

When packages move actors, they will use the same movement path that already updates trigger
volumes, so triggers see the actor with no extra code.

## Scene packages

A scene's package action holds an actor ([scenes](scenes.md#package-actions)). While
it holds one, the selector picks from the action's packages, not from the actor's `PKID` list,
and picks again at once. When the action ends, the actor picks from its own list again.

A procedure's place is the package's first location input (`PLDT`). OpenSky can place
these kinds: near a reference, in a cell (the cell reference), a reference alias of the
scene's quest, near the actor itself, and the actor's editor location. The `move` command goes
to the NPC mover. The mover's arrival or give-up ends the move. A move that cannot start for
another reason, such as no path, fails the machine. In the game an actor beside the navmesh first
joins it by a ground walk, and in a cell with no navmesh only a goal less than 512 units away in
X and Y is reached ([paths off the navmesh](navigation-off-mesh.md#joining-the-navmesh)).

At most eight actors walk a path at once, to bound the cost; this limit is OpenSky's. A move
that finds all eight slots taken waits in a queue, asked again on each tick: scene and alias
walks first, then the others in the order they asked. A waiting move searches no path.

The action is done when the tree completes or fails. Travel completes on arrival. Wander,
sandbox, sleep, and eat never complete. An unsupported procedure fails at once.

### The player in a scene package

The player has no NPC mover. After a script calls `SetPlayerAIDriven(true)`, a scene package
can hold the player too, with the base `Player` (`NPC_` 0x000007). A move finds a navmesh path, as an
NPC's move does, then turns the view to each waypoint and holds forward. The player's own
capsule and walk speed carry the player. A static-pathing patrol walks the player along its
smoothed curve, with full collision, as an NPC's does
([static-pathing patrols](static-pathing-patrols.md)). Arrival within 40 units of the last
waypoint ends the move. `MQ101` uses this after the cart ride: Scene4 walks the
player to `MQ101PlayerMoveLineMarker1`, then sets stage 75, which opens the race menu.

## Alias packages

A quest alias can add packages to the actor in it (`ALPC`). While the quest runs, the selector
picks from the alias packages first, then from the actor's own list. When several running quests
hold the actor, the quest with the highest priority gives the packages. Source: the Creation Kit
wiki page "Quest Alias Tab".

An alias package runs its machine, as a scene package does. A patrol's start marker is its first
single-reference input (`PTDA`): a reference, or a reference alias of the quest. The path is the
start marker, then each unkeyed linked reference (`XLKR`) after it, until the chain ends or comes
back to a marker it already passed. OpenSky reads the markers from the plugins, so a path can go
through cells that are not loaded. A plain patrol whose chain comes back ends at that marker.

The patrol template's four Bool inputs are "Repeatable?", "Start At Nearest?", "Ride Horse if
Possible?", and "Static Pathing?". A repeatable patrol walks from its last marker back to its first
and goes on. Each lap ends the package: the end fragment and `OnPackageEnd` run, and a scene action
that waits for the package is done. The actor keeps walking for as long as it holds the package,
which is the Creation Kit wiki's note on `OnPackageEnd`. A one-marker patrol has no lap and ends.
"Start At Nearest?" starts the walk at the marker nearest the actor, by horizontal distance among
the markers in the actor's worldspace. A repeatable patrol walks the markers it skipped on the way
round. A plain one drops them. A static-pathing patrol ignores this input
([static-pathing patrols](static-pathing-patrols.md#the-path)).

The `MQ101` cart horse patrols are not repeatable and use static pathing, so a cart stops only at
the last marker of each patrol. Their routes, and the gate triggers that move them on, are in
[opening cart ride](opening-cart-ride.md).

## When a walk ends

In the game, a walk to a target that moves is planned again once the target is more than the
smaller of 0.75 × reach and 300 units from the walk's goal
([activate procedure](activate-procedure.md#reach)).

In OpenSky, a walk that ends reports its rest pose after the movement runtime stored its own state,
so a listener may start the next move at once, as a patrol does at each marker. A report during the
runtime's update would be overwritten by that update's older copy.

## A walk whose path fails

What the game does after a path fails, and how a patrol and an Activate procedure go on, is in
[navigation](navigation.md#a-walk-whose-path-fails).

## Travel arrival

A Travel to a place with a radius ends when the actor stands in its area: in the place's cell or
worldspace, within the radius across, and within a height difference of at least 100 units. The
game checks this when the step starts and on each update. A loaded actor also ends the step when
its path ends; one that cannot reach the area asks for the path again, with no time-out.

A Sequence goes on in the same update, up to 20 tree steps. In the shop template,
Sequence[Travel, UnlockDoors, Simultaneous[Sandbox, KeepAnEyeOn]], the doors open in the update
the Travel ends ([owners lock and unlock](crime.md#owners-lock-and-unlock)).

While the actor's cell is not loaded, the tree keeps running. Travel walks the actor over game
time. An actor outdoors, or in no cell, whose position gives no path data is moved straight to
the destination. UnlockDoors acts while the actor is unloaded too. When the cell's actors attach,
a Travel with a radius over 200 units puts the actor on a navmesh point in its area: the radius
is capped at 5000 units, and the search round the centre is half the radius, capped at 256. An
actor already in the area is only put on the navmesh where it stands. Earlier steps do not run
again, and this pass never unlocks doors. Doors on the way: [NPC door travel](npc-door-travel.md).

OpenSky ends a walking Travel in its area on the actor's tick. It runs no trees while the cell
is not loaded ([in OpenSky](unloaded-actors.md#in-opensky)), so a shopkeeper unlocks
once the shop is loaded and she stands in the Travel's area.

## Actors far from the player

In the game, an actor's packages keep running while its cell is not loaded. It walks its path
cell by cell through load doors, at a slower update rhythm, and a new game places each persistent
actor where its package puts it at that hour. [Actors outside the loaded area](unloaded-actors.md)
has the levels, the update rhythm, time skips, and placement on arrival.

OpenSky puts an unloaded persistent actor at its package's place once per low-level update,
and has it step out of its house door when the place is loaded. It does not walk the path while
unloaded ([in OpenSky](unloaded-actors.md#in-opensky)).

## Walking into another cell

An actor that walks into another cell moves into that cell's references, the way `MoveTo` moves
one ([reference identity](reference-identity.md#moved-references)). The cell it left is rebuilt
without it. Until both cells are rebuilt it is in neither, and it keeps its package for 1 s and 120
frames. Without this, a horse far from its plugin cell would vanish when that cell unloads. A
vehicle follower, such as a cart, does the same in another loaded cell ([vehicles](vehicles.md)).

OpenSky's choices: a line with no voice length lasts 3 s. A follower whose Morality cannot be
read is treated as Morality 3, so it commits no crime.
