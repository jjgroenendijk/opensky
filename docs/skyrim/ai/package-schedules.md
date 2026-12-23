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

The Guard procedure warns and attacks an actor that enters a guarded area. Its distances, its
warnings, and who counts as an intruder are on the [Guard procedure](guard-procedure.md) page.

## A place near a linked reference

A package's place can be "near linked reference" with a keyword. The game takes the actor's link
with exactly that keyword.

- Without the link, or when its target is not in memory, there is no place, and the procedure fails.
  It tries again at each update.
- The place holds the reference and reads its position live, so the place moves with it.
- The place is tested at each update. When the reference is gone, the place is built again from the
  link. When that fails, the procedure fails.
- The reference may stand in another interior or worldspace, and may be disabled. Only two things
  are tested: it is in memory, and it has a cell or a worldspace. A persistent reference is in
  memory, most likely also when its interior was never loaded.

A place near a reference that the package names (kind 0) follows the same rules. The actor walks to
a place in another cell [through load doors](npc-door-travel.md), and an unloaded actor slides along
the same kind of route.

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
next pick. The start of a scene's package action sets the actor's package directly, and the end of
the action asks for a normal pick. An actor that holds a scene package makes no picks ([package
actions](../dialogue/scene-package-actions.md#the-package)). A dead or dying actor does not pick.
Inside a package, the procedure tree checks its branch conditions again every 3 real seconds.

**The same package again.** When the pick gives the package that already runs, it goes on unchanged:
no event, and the step, its counts, and its timers stay.

**A script's `EvaluatePackage`** only sets a mark, and the next update makes the pick:

- The pick waits while the actor sits down or gets up. It is allowed in the sit states 0, 3, and 7.
- It may interrupt a package with the Must Complete flag.
- When the same package wins, the step goes on at the same place. Only the present walk is dropped,
  and the step plans a new path.
- When another package wins, the normal change happens.

The game also has a harder reset, which `EvaluatePackage` never uses. It ends combat, drops the
package, and starts the winner from the beginning, even when it is the same package.

Some package flags change the pick. Source: <https://ck.uesp.net/wiki/Package_Flags>.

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

### Picks at the other levels

The rules above hold at the High [process level](ai-process-levels.md). The others have no 15 s
timer:

| Level | Normal play | During a sleep or a wait |
| --- | --- | --- |
| High | The rules above | No pick until the rest ends |
| Middle-high | At every update. A few states hold it back, such as sitting down or a talk | At each step of 900 s |
| Middle-low | By the hour rule below, tested at each update | The same rule, once per step of 900 s |
| Low | At every update | At each update of 3600 s |

The hour rule compares the whole game hour with the stored hour. When they differ, the actor picks.
No package, a finished package, or a script request always makes it pick. Only the picks at High and
Middle-high store the hour:

- An actor that came down from High keeps its package until the hour changes. After that it picks at
  every update.
- An actor that came up from Low has a stored hour of 0. It picks at every update, except between
  0:00 and 1:00.

An actor on an alarm package keeps that package. When a rest ends, every actor picks.

## Procedure machines

Some procedures have a page of their own: [Activate](activate-procedure.md),
[Find](find-procedure.md), [ForceGreet](force-greet-procedure.md), [Guard](guard-procedure.md),
[HoldPosition and KeepAnEyeOn](hold-and-watch-procedures.md), [Sandbox](sandbox.md),
[UseWeapon](use-weapon-procedure.md), and FlightGrab, the [dragon grab](../world/dragon-grab.md).
What each procedure does far from the player is in
[procedures by level](ai-process-levels.md#procedures-by-level).

A follower sneaks while its target sneaks. Some followers [sprint](#a-follower-that-sprints).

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

### A follower that sprints

Outside combat, only a Follow step makes an NPC sprint. All of these must hold:

- the followed actor is the player;
- the follower's own choice at that moment is to run;
- the player sprints, or the follower is more than 500 units away. The 500 is built in. The Creation
  Kit wiki names `fFollowStartSprintDistance`, 300 units
  (<https://ck.uesp.net/wiki/Follow_(Procedure)>).

A follower of anybody else does not sprint, and no package speed gives a sprint. No decision to
sprint was found for fleeing. The limits of every sprint are on [combat
approach](../combat/approach.md#sprint).

## Procedure tree

A template's branches form a tree ([packages](../formats/packages.md#procedure-tree)). The branch
rules come from the Creation Kit wiki page <https://ck.uesp.net/wiki/Category:Package_Templates>:

- Sequence runs its children in order. After its last child it reports success.
- Stacked runs the first child whose conditions are true.
- Random runs one child with true conditions, picked at random.
- Simultaneous runs all its children at once. It ends when any child is finished. With flag 2 in
  `PRCB` it ends when all of them are finished in the same update. `SitTarget`, `Sit`, and `Eat` use
  that flag. The branch never reports a failure.
- A Sequence, Stacked, or Random whose `PRCB` repeat flag is set starts again when it succeeds, and
  reports no success. A repeating Random shuffles its children again once all of them were used. No
  repeat was seen for Simultaneous.
- A procedure with `FNAM` set ends the whole package when it succeeds.
- Each step of a Sequence, and each repeat, starts fresh and reads its inputs again.
- The next step of a Sequence, and the next repeat, starts in the next update. Only a Find that
  succeeds lets the tree go on in the same update, with up to 20 passes. There is no other wait.

### A step that fails

A failed step is finished, like a step that succeeded, but it never ends the package. This holds at
every process level, in and outside scenes.

- After a failed step of a Sequence the next step with true conditions starts in the next update. The
  failed step is not tried again. That this also holds after the actor's cell loads is inferred.
- The last step of a tree keeps its state and runs again at each update, after a success and after a
  failure. There is no wait and no limit. Only the repeat flag takes a Sequence back to its first
  step.
- A Sequence or a Stacked fails itself only when no child has true conditions. It starts at its first
  child again in the next update.
- A refused cast is no failure. At the High level UseMagic asks again at each update, and the number
  of casts left stays. Without a target, a spell, or a place the step fails.

Example: in Sequence[UseMagic, Travel] with an empty target alias the actor starts to walk one update
later and never casts. A package with only that UseMagic casts as soon as the alias is filled.

### When a package ends

Only the success of a step with `FNAM` ends a package. The end of the tree does not, and a branch
never does, whatever its flags. So a tree that reaches its end without such a success leaves its
package running. The repeat flag has no part in this.

- The end fragment and `OnPackageEnd` run together at the first success of a step with `FNAM`, and at
  most once in one run of the package. Later successes send nothing. A new run starts when the actor
  changes package, or when its package is restarted.
- The tree of an ended package keeps running, except at the Middle-high level.
- When the next pick gives the same package, nothing is sent, and the package stays ended.
- A package that another one replaces gets `OnPackageChange`, not `OnPackageEnd`.

Example: the root of `ActivateSpecialFurniture` repeats, and its Activate step has no `FNAM`. The
actor sits, the step succeeds at each update, and no end event ever comes. `UseMagicRepeat` has the
flag on its step: the event comes after the first cast, and the casts go on.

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
and goes on. Its step has `FNAM` and succeeds at the end of each lap, so by the [general
rule](#when-a-package-ends) only the first lap ends the package. The end fragment and `OnPackageEnd`
then run once, and a scene action that waits for the package is done. That later laps send nothing is
inferred from these facts. The actor keeps walking for as long as it holds the package. A one-marker
patrol has no lap and ends.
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

Several procedures use a blocked wait: the game gives the actor a short wait package of its own,
which stops the walk for 0.02 game hours. That is 3.6 real seconds at the default timescale. An
actor that already has it, or that is, for example, sitting down or in dialogue, does not get it.

| Procedure | After a failed path, at the High level |
| --- | --- |
| Travel | Does not fail. Blocked wait, then it asks again, with no limit |
| Escort | Does not look at the failure. It asks again when no path runs and 1 s has passed since its last request |
| Follow | Asks again in the next frame |
| KeepAnEyeOn | Asks again at the next update while the target is out of view, as Follow does |
| Sandbox, on its way to its area | Blocked wait, then it asks again |
| Sandbox, on its way to an activity | That activity gets a weight of 0, and another one is picked |
| Sleep, Sit | Blocked wait, then it asks again. It fails only when there is no usable furniture |
| Acquire | Tries another target that it can reach, else blocked wait |
| Use idle marker | The procedure fails |
| Wander, near its area | Picks a new random point when its idle timer runs out |
| Wander, away from its area | Asks again in the next frame |
| Patrol | Asks again at once for the same point. It fails only with no marker |
| Flee | Asks again at once |
| A walk in combat | Asks again every 0.25 s and gives up after 1 s ([combat paths](navigation-off-mesh.md#combat-paths)) |

Eat and Guard most likely do not walk themselves. In the vanilla Eat package the steps Travel,
Sandbox, Acquire, and Sit walk, and in the vanilla guard post package a Travel step beside the Guard
does. A UseWeapon package is a tree of Travel, Find, Wander, Acquire, and UseWeapon steps, so the
rules of its Travel and Acquire steps apply.

At the Middle-high level a failed path ends a Travel step with success. When the package has the Must
Complete flag, the failed path is dropped instead, and the actor asks for a new one on a later
update.

The game starts at most 2 new path requests of packages in one frame. A frame that turns some away
raises the limit of the next frame by 1. A frame that turns none away sets it back to 2.

## Travel arrival

A place near a reference has a radius of at least the base radius of its
[kind](../scripting/game-setting-rules.md#arriving-at-a-furniture-or-marker): 50 for an X marker or
heading marker, 150 for furniture, and 100 for any other reference. This holds for every procedure.
The height limit is the larger of 100 and the radius. `Skyrim.esm` sets the 50 and the 150. Both 100s
are defaults in the program: they are game settings, but no installed plugin has a record for them.

A Travel aims at the centre of the place, never at a random point. The radius is how near the path
may end, and 0 becomes 35. What ends the step depends on the
[process level](ai-process-levels.md):

| Level | The step ends |
| --- | --- |
| High | When its path completes. There is no test of the area before that, not at the start and not on each update. A failed path does not end it: after a short time the actor asks again, with no time-out |
| Middle-high | When its path completes. A failed path ends it too, unless the package has Must Complete |
| Middle-low, Low | On any update in which the actor stands in the area, also the first |

```mermaid
flowchart TD
    A[Loaded actor, Travel starts] --> B[Ask for a path to the centre]
    B --> C{Radius of the place}
    C -- "at or below the base radius" --> D[Slow down and end at the centre]
    C -- "above the base radius" --> E[End where the path enters the radius<br/>for the last time]
```

The second end uses the flat radius less 1 unit, and 180 units up and down. So a loaded actor that
already stands inside a large radius takes no real step, and the Travel ends soon after, most likely
within a few updates. With a small radius it walks to the centre.

An actor that has just risen to High and already stands in its place follows the same rule. Its
[placement](../actors/unloaded-actors.md#arriving-in-the-loaded-area) clears the old path and does not
end the step, so the step ends when a new path completes. This case most likely needs an actor that
got inside after its last test at a low level, by its last move or by the placement. An actor that
stands inside at the start of an update at Middle-low or Low ends its step there.

Example: a Travel to an X marker with radius 0 has a radius of 50, so the actor walks to the marker
itself. With radius 500 it stops about 500 units away.

Only a heading marker or an idle marker gives the walk an end heading, with 5 degrees allowed. The
path carries that heading. Travel then sends one turn request and succeeds in the same update, with
no wait for the turn. At any other goal, a plain X marker or a piece of furniture included, the
actor keeps the direction it walked in.

The goal follows a reference that moves. The actor gets a new path when the reference is more than
300 units from the present goal, or 100 units when the reference is an actor.

The next step of a Sequence starts in the [next update](#procedure-tree), at the High level one frame
later. In the shop template, Sequence[Travel, UnlockDoors, Simultaneous[Sandbox, KeepAnEyeOn]], the
doors open in the update after the one in which the Travel ends ([owners lock and
unlock](../crime/bounty.md#owners-lock-and-unlock)).

While the actor's cell is not loaded, the tree keeps running. Travel walks the actor over game time.
An actor outdoors, or in no cell, whose position gives no path data can be moved straight to the
destination ([the conditions](npc-door-travel.md#the-route-and-the-door)). UnlockDoors acts while
the actor is unloaded too. When the actor goes from the Low or Middle-low level straight to High, a
Travel puts it on the navmesh. An actor already inside an area with a radius over 200 units gets a
random point in it. Any other actor is put on the navmesh point nearest to where its walk had
brought it ([arriving in the loaded
area](../actors/unloaded-actors.md#arriving-in-the-loaded-area)). Earlier steps do not run again,
and this pass never unlocks doors. Doors on the way: [NPC door travel](npc-door-travel.md).

## Actors far from the player

In the game, an actor's packages keep running while its cell is not loaded. It walks its path cell
by cell through load doors, at a slower update rhythm, and a new game places each persistent actor
where its package puts it at that hour. [Actors outside the loaded
area](../actors/unloaded-actors.md) has the levels, the update rhythm, time skips, and placement on
arrival.
