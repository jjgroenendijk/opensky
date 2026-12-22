---
type: Game Behaviour
title: Actor package schedules
description: How an actor's AI package is picked from its ordered stack, when it is picked again, the
  package flags, the procedure tree, furniture, alias and scene packages, and Travel arrival
  in the game.
tags: [engine, ai, actors, packages, schedules, navigation]
---

# Actor package schedules

An AI package tells an actor what to do at a time of day, such as "sleep at home from 22:00". The
record is on the [packages](../formats/packages.md) page.

## Guard

The Guard procedure reads RestrictedArea, SuspiciousOf, WarnOnlyRadius, and
ImmediateAttackRadius, in that order (<https://ck.uesp.net/wiki/Guard_(Procedure)>). The guard then
warns by the [aggro radius](aggro-radius.md) rules, with these distances:

| Distance | Value | Without the input |
| --- | --- | --- |
| Warn | WarnOnlyRadius | The radius of RestrictedArea |
| Warn or attack | The radius of RestrictedArea | |
| Attack at once | ImmediateAttackRadius | 0 |

- They are 3D distances from the area's centre reference, not from its edge. An area with no
  reference is measured from the guard itself, and follows it. Its radius stays the same, and for a
  point the point's cell also counts as inside while the guard warns.
- A whole cell has no limit: the intruder is always inside, every warning counts, and
  WarnOnlyRadius does nothing. ImmediateAttackRadius still works, from the guard.
- The first search for an intruder uses the place's own point. The largest of the area's radius,
  WarnOnlyRadius, and ImmediateAttackRadius is the limit, both flat and in height, and a point's
  area radius is at least 100 units. The guard must be in the point's cell or worldspace. For a cell
  the search takes in everybody the guard detects.
- The guard takes the first match in its own detection list, not the nearest.
- The guard draws its weapon (graph event `WeapEquip`). A timer starts at 0, and each time it
  reaches `fWarningTimer` seconds (5) the guard says a `TRES` trespass line and the timer starts
  again. So the first line comes after 5 s.
- A warning needs the guard to face the intruder within 20 degrees (80 while moving) and to detect
  it at that moment. If not, there is no line and no count, and the guard tries again at each
  update.
- Only warnings inside the area's radius count. The guard attacks when the timer ends after more
  than 2 counted warnings, so after the third. In the ring outside the area it warns for ever.
- When the intruder leaves all distances, the count goes back to 0 and the guard sheathes
  (`Unequip`). Both event names were read from the human graph of the install.
- `fAITrespassWarningTimer` belongs only to trespass in a home. `iGuardWarnings` (2) is in
  `Skyrim.esm`, but the game never reads it.
- When the guard warn list (`GWOR`) gives a valid package, that package runs in place of the
  warning. The intruder is its threat, and the area's reference its guarded place.

Example: an intruder stands in the area. The guard warns at 5, 10, and 15 s and attacks at 20 s.
Example of the first search: a point with an area radius of 512 and a WarnOnlyRadius of 1,024 is
searched up to 1,024 units flat and up to 1,024 units up or down.

`GetTrespassWarningLevel` gives the counted warnings. In a home owner's trespass package it gives
that package's own count, one more for each spoken line, and in any other package -1. The graph
event names are the vanilla ones as far as known; they are not in an open spec.

## A place near a linked reference

A package's place can be "near linked reference" with a keyword. The game takes the actor's link
with exactly that keyword.

- Without the link, or when its target is not in memory, there is no place, and the procedure fails.
  It tries again at each update.
- The place holds the reference and reads its position live, so the place moves with it.
- The place is tested at each update. When the reference is gone, the place is built again from the
  link. When that fails, the procedure fails.

What a sandbox does when its centre moves away is on the
[sandbox](sandbox.md#a-centre-that-moves) page.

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

The situations are code-driven behaviours. The wiki names them but not their ranges.

A combat override package runs in place of combat. When the actor is given a package whose
interrupt override (`PKDT` offset 5) is 4, combat, the game sets Ignore Combat
on the package's running copy. If the actor is not in combat, its AI updates, and a drawn weapon
is sheathed under weapons unequipped.

## Picking a package

An actor's packages come from its `PKID` list. The list follows the template chain only when the AI
packages template flag is set (see [actor records](../actors/actor-resolution.md#template-chain)). A
local empty list stays empty when the flag is clear.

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
  in a cell the actor owns ([package flags](../formats/packages.md#flags)). Near the player, at
  the High process level, the flag ends nothing. When the actor goes to the Middle High level,
  the package ends once and the actor picks again.

## Procedure machines

A follower sneaks while its target sneaks. It sprints while the target sprints, or while it is more
than 300 units behind (`fFollowStartSprintDistance`, <https://ck.uesp.net/wiki/Follow_(Procedure)>).

A patrol whose "Static Pathing?" input is true does not use the navmesh. It walks one smoothed
path through all its markers, with full collision and no stuck or blocked rules
([static-pathing patrols](static-pathing-patrols.md)). That input is the last of the Patrol
procedure's six inputs, by the `BNAM` names in the vanilla `PatrolStaticPathing` template.

A package whose "Ride Horse if possible?" input is true rides the actor's horse, when the actor
has one ([vehicles](../world/vehicles.md#riders)). The horse then walks the package, and its
arrivals move the rider's package on. The Travel and Patrol templates both have this input. It is
found by its `BNAM` name in the template, because its index differs: 2 in Travel (`00016FAA`), 6
in Patrol (`00017723`) and in `PatrolStaticPathing` (`0001722F`, the cart horses' template),
read on the install. A package without the input, or with it false, takes
the rider off, and the horse stops where it is. In the opening, the riders wait on their horses
with a travel package (`MQ101TulliusHoldPosition`) before their patrols start.

## Procedure tree

A template's branches form a tree ([packages](../formats/packages.md#procedure-tree)). The branch
rules come from the Creation Kit wiki page <https://ck.uesp.net/wiki/Category:Package_Templates>:

- Sequence runs its children in order. It fails when a child fails.
- Stacked runs the first child whose conditions are true.
- Random runs one child with true conditions, picked with the package's seeded generator.
- Simultaneous runs all its children at once. It ends when any child succeeds. A failed
  child stops alone, and the branch fails only when every child failed.
- A branch whose `PRCB` repeat flag is set starts again when it succeeds.
- A procedure with `FNAM` set ends the whole package when it succeeds.

Each procedure reads its parameters through its `PKC2` indexes. A Find writes what it found
into its third parameter, an object list. A later procedure that names the same input, such
as an Acquire, takes that list as its targets. A package with no branch list runs its own
procedure, with its first location and its first target as inputs.

## Furniture

A Sit package walks to a seat of its target furniture and sits there. A Sleep package does the
same with a bed's sleep marker. A template whose procedure tree holds "Sit" is a sit package, even
when the tree also holds "Wait", because the vanilla `SitTarget` tree is
Sequence[Sit, Simultaneous[Sit, Wait]]. An Activate procedure with a furniture target also seats the
actor, and ends once the actor sits, as in the opening's `ActivateSpecialFurniture` packages
([activate procedure](activate-procedure.md#at-the-target)). Which seat the actor takes,
and what sitting does, is in [furniture](../world/furniture.md).

## Scene packages

In the game an actor beside the navmesh first joins it by a ground walk, and in a cell with no
navmesh only a goal less than 512 units away in X and Y is reached ([paths off the
navmesh](navigation-off-mesh.md#joining-the-navmesh)).

## Alias packages

A quest alias can add packages to the actor in it (`ALPC`). While the quest runs, the selector
picks from the alias packages first, then from the actor's own list. When several running quests
hold the actor, the quest with the highest priority gives the packages. Source: the Creation Kit
wiki page "Quest Alias Tab".

An alias package runs its machine, as a scene package does. A patrol's start marker is its first
single-reference input (`PTDA`): a reference, or a reference alias of the quest. The path is the
start marker, then each unkeyed linked reference (`XLKR`) after it, until the chain ends or comes
back to a marker it already passed. A plain patrol whose chain comes back ends at that marker.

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
[opening cart ride](../world/opening-cart-ride.md).

## When a walk ends

In the game, a walk to a target that moves is planned again once the target is more than the
smaller of 0.75 × reach and 300 units from the walk's goal
([activate procedure](activate-procedure.md#reach)).

## A walk whose path fails

What the game does after a path fails, and how a patrol and an Activate procedure go on, is in
[navigation](navigation.md#a-walk-whose-path-fails).

## Travel arrival

A Travel to a place with a radius ends when the actor stands in its area: in the place's cell or
worldspace, within the radius across, and within a height difference of at least 100 units. The
game checks this when the step starts and on each update. A loaded actor also ends the step when
its path ends; one that cannot reach the area asks for the path again, with no time-out.

The goal follows a reference that moves. The actor gets a new path when the reference is more than
300 units from the present goal, or 100 units when the reference is an actor.

A Sequence goes on in the same update, up to 20 tree steps. In the shop template,
Sequence[Travel, UnlockDoors, Simultaneous[Sandbox, KeepAnEyeOn]], the doors open in the update
the Travel ends ([owners lock and unlock](../crime/bounty.md#owners-lock-and-unlock)).

While the actor's cell is not loaded, the tree keeps running. Travel walks the actor over game
time. An actor outdoors, or in no cell, whose position gives no path data is moved straight to
the destination. UnlockDoors acts while the actor is unloaded too. When the cell's actors attach,
a Travel with a radius over 200 units puts the actor on a navmesh point in its area: the radius
is capped at 5000 units, and the search round the centre is half the radius, capped at 256. An
actor already in the area is only put on the navmesh where it stands. Earlier steps do not run
again, and this pass never unlocks doors. Doors on the way: [NPC door travel](npc-door-travel.md).

## Actors far from the player

In the game, an actor's packages keep running while its cell is not loaded. It walks its path cell
by cell through load doors, at a slower update rhythm, and a new game places each persistent actor
where its package puts it at that hour. [Actors outside the loaded
area](../actors/unloaded-actors.md) has the levels, the update rhythm, time skips, and placement on
arrival.
