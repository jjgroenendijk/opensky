---
type: Subsystem
title: Actor package schedules
description: How OpenSky picks the current package for each loaded actor, runs its procedure machines
  and tree, places scene and alias packages, and handles actors far from the player.
tags: [engine, ai, actors, packages, schedules, navigation]
---

# Actor package schedules

The game's rules are on [the Skyrim page](../../skyrim/ai/package-schedules.md).

This page explains how OpenSky picks the current package for each loaded actor. The record is on the
[packages](packages.md) page.

## Package lists

The situation of an actor picks its override list:

| Situation | When |
| --- | --- |
| Combat | The actor is engaged, or runs its combat override package and is still hostile |
| Spectator | The actor does not fight, its package lets it watch, and it [notices](../../skyrim/dialogue/watching-and-bodies.md#the-detection-pass) a fighter within 2,000 units. It keeps watching for `fAISpectatorRememberThreatTimer` (5 s) after the fight ends |
| Observe dead body | Its package lets it react to bodies, and it notices one within 400 units |
| Guard warn | Its Guard procedure warns an intruder, until the warn package's tree ends |

So the combat loop treats the actor as one whose package ignores combat. Only actors with an
override list are checked, so the scan is cheap in a crowd.

## Picking a package

OpenSky walks the list in record order. It picks the first package whose `PSDT` schedule matches
the time and whose conditions are true.

A package can have a template chain. The package itself still owns the schedule and conditions.
The last template in the chain gives the procedure kind. A missing package is skipped while
picking. A missing template or a loop in the chain is an error.

## When to pick again

OpenSky picks a loaded actor 15 real seconds after its last pick, and at the first update in another
whole game hour, forwards or back. A callback fires only when the picked package changes.

A loaded actor is always at the High [process level](ai-process-levels.md#in-opensky), so a package
with offers services and continue if the player is near goes on while its actor is loaded. When the
cell the actor owns is unloaded with it, the package ends once, and its end event runs. When the
actor is loaded again it picks, and the same package starts from its beginning.

## Procedure machines

A procedure machine is a small state machine for one procedure. It sends commands to movement
and animation, and asks the world for every other act (`PackageAction`). It does not own any of
these systems. The parameter order of each procedure is the one on its Creation Kit wiki page,
for example <https://ck.uesp.net/wiki/Find_(Procedure)>. It was checked against the `BNAM`
input names of the vanilla templates.

A "near linked reference" location, and a target or a patrol start marker that is a linked
reference, use the link of the actor's own placed record with the right keyword. A persistent
reference counts as in memory, loaded or not, also in another cell or worldspace. A walk to it names
the interior or worldspace of its goal, so the route goes [through load doors](npc-door-travel.md).
Without a place the procedure fails, and its step then follows the rule of [a step that
fails](../../skyrim/ai/package-steps.md#a-step-that-fails). When the reference of a running
procedure is gone and the link gives no place, the machine gets `placeLost` and fails the same way.

The place of a running procedure follows its reference. `PackageCoordinator` reads the position on
each tick and sends it to the machine as `placed` when it changed. A Travel then asks for a new path
by the game's two distances, and a [sandbox](sandbox.md) moves its centre. A reference that is
unloaded leaves the place where it was last.

| Procedure | Behavior |
| --- | --- |
| Travel, FollowTo | Move to the target, then finish |
| Patrol | Move to the start marker, then along its linked references, then finish. With static pathing, one path from where the actor stands, with no navmesh leg |
| Orbit | Walk eight points round a circle between the two radii, as a patrol |
| Hover | Move to the place, raised by the height input, then finish |
| Wander | Pick seeded random points in a radius, wait 1 second, repeat |
| Sandbox | Timed activities in the place, and meals ([sandbox](sandbox.md)) |
| Sleep | Move to the target, then ask for a sleep loop |
| Eat | Where the actor is, ask for the idle of eating its food at each update; fail without a food ([sandbox](sandbox.md#eating)). It does not end by itself |
| Sit | Move to a free seat of the target furniture, then sit; done when seated |
| UseIdleMarker | Move to the marker, then finish; the idle marker plays as in sandbox |
| Wait | Stay in place; with a time input, finish after it |
| HoldPosition | Nothing by itself. In a fight the actor keeps to the area of the place ([hold and watch](../../skyrim/ai/hold-and-watch-procedures.md)) |
| KeepAnEyeOn | Watch the targets, follow one that goes out of sight. It does not end by itself ([hold and watch](../../skyrim/ai/hold-and-watch-procedures.md)) |
| FlightGrab | Catch the target in flight ([dragon grab](../../skyrim/world/dragon-grab.md)); an actor that does not fly only waits |
| Guard | Hold the place; warn an intruder, then attack ([aggro radius](aggro-radius.md#the-guard-procedure)) |
| LockDoors, UnlockDoors | Lock or unlock the load doors in the place that the actor owns |
| Find | List what matches in the loaded cells of the place, in containers, on actors, and in its own inventory; look again after 3 to 5 seconds ([Find](../../skyrim/ai/find-procedure.md)) |
| Acquire | Go through the list and take what the package allows, until the actor has the wanted number ([taking](../../skyrim/ai/find-procedure.md#taking-what-it-found)) |
| Activate | Walk to the target, then activate it, as often as "Number to Activate" says ([activate procedure](activate-procedure.md)) |
| Say | Speak one line of the topic, and finish when the line ends |
| ForceGreet | Walk into its own place, wait for the player in the trigger place, open the conversation with the topic of the package |
| DialogueActivate | Walk to the place. With the player as target, open the conversation; with an NPC, send `ADIA` and wait up to 20 s for a quest to answer, as in [random conversations](../../skyrim/dialogue/random-conversations.md#the-dialogueactivate-procedure) |
| Follow | Walk to the target each time it is out of range; sprint or sneak with it |
| Escort | Walk to the place; stop while the escorted actor is too far behind |
| Flee | Run to the place, or to the cheapest place away from the threat until it is far enough |
| UseWeapon | Walk to the place, take the weapon in hand, and attack the target in barrages without a fight; with a staff, only aim at it ([UseWeapon](../../skyrim/ai/use-weapon-procedure.md)) |
| UseMagic | Walk to the place, then cast the spell |
| Shout | Without Just Headtrack, get up from a seat, walk to the place, and turn the body to the target within 5°; with it, stay seated and only turn the head; it is ready at once. Then cast the highest word slot that has a word and a spell ([an NPC shout](../../skyrim/magic/shouts.md#an-npc-shout)) |

- Followers of one leader keep `fFollowSpaceBetweenFollowers` (192 units) apart: a follower's goal
  moves away from each other follower that stands closer. A running follower slows on its last leg,
  down to `fFollowRunMinSlowdownMultiplier` (0.75) of its running speed. The CK wiki table names
  both settings with no use, so both uses are OpenSky's reading.
- Only the player's gait is known, so a follower of an NPC sprints only to catch up.
- A bumped actor leaves its package for a short time ([bump
  reactions](../combat/bump-reactions.md)).

A walk over an exterior cell whose terrain is not loaded slides along its path line instead of
falling. Without this, an actor ahead of the loaded area falls through the world.

An unsupported procedure fails, on purpose. No package of the vanilla plugins has one.
Random points are even over the area (the radius is `sqrt` of a random number), and use the same
seeded generator as conditions.

## Procedure tree

OpenSky rebuilds the tree from the flat list and runs it.

The next step of a Sequence and each repeat start on the actor's next update, and only a Find goes
on at once. A failed step that nothing follows is kept in `retries` and runs again on the next
update, while the steps beside it go on. The package ends at the first success of a step with
`FNAM`, and its tree runs on ([when a package
ends](../../skyrim/ai/package-steps.md#when-a-package-ends)). A scene action waits for that end.

When the tree is over, its last step stays in `running` in the state `complete`. On each tick the
machine gets the event `repeated` with the actor's place, and does what [a repeat of its
kind](../../skyrim/ai/package-steps.md#a-repeat-of-the-last-step) asks. A repeat does not move the
tree on and sends no event. A Simultaneous branch with nothing after it stays as a whole: the steps
behind its first finished child move from `running` to `held` and keep their state, and `balance`
puts them back when that child goes on. When a held step was walking, its walk is asked for again. A
Travel, Escort, UseWeapon, or UseIdleMarker counts as outside its place by the flat radius and the
height limit of a Travel. `walkIsDone` marks a walk that ended at its goal, so a [rider that is
still outside](../../skyrim/ai/package-steps.md#outside-the-place) asks for no new one. An unloaded
actor repeats Travel, Flee, and Find only.

An act that the world finishes at once feeds its result back in the same call. One actor goes at
most 20 results deep in one call. A deeper result waits for the actor's next tick.

Several procedures can run at once, but only one walks: the last one that asked for a move.
A seated Sit counts as success when it has `FNAM`, so the vanilla `SitTarget` package
ends once the actor sits. It also counts when a later step of its Sequence waits on it:
`dunCGAlduinPerchShoutTemplate` is Sequence[Sit, Shout], and the dragon shouts from the
perch. Otherwise a Sit never ends ([Creation Kit wiki](https://ck.uesp.net/wiki/Sit_(Procedure))).

## In a session

On each world tick, the app adds actors that came into range and removes those that left. New
actors are picked against the live clock, quest and actor state, and enable state.

Every simulated actor runs the procedure tree of its current package, whether the actor's own
schedule picked it or a scene or alias holds it. When the pick changes, the old tree stops: its
change fragment runs, a walk it started stops, and the new tree starts with its begin fragment.
A scene or alias package wins over the schedule while it holds the actor. When it lets go, the
schedule picks again and the new tree starts from its root.

The actor's own tree waits, and a new one starts after the wait. An Acquire is the exception: after
a fight it goes on with the same item
([taking](../../skyrim/ai/find-procedure.md#taking-what-it-found)). The tree waits:

- while a conversation or an arrest holds the actor,
- while the actor fights. In combat a combat package normally replaces the chosen package. A
  package with the Ignore Combat flag is kept instead, so its tree runs on. An actor with combat
  AI keeps its combat state, but its combat behaviour is suspended while the package runs, and
  restarts as `Combat` or `LowCombat` once a package without the flag runs. A combat override
  package gets the flag on its running copy, as above,
- while the actor is dead, for good,
- while the actor is a mount with a rider ([ridden
  mounts](../../skyrim/ai/ai-process-levels.md#ridden-mounts)). It makes no pick either.

A sandbox procedure does not walk while the idle runtime has sent the actor to an idle marker
([idles](../animation/idle-runtime.md#marker-claim)). Its walk counts as done, so it waits and asks
again, and the marker's idles play.

After a walk that gave up, most procedures ask for it again by the [rule of their
kind](../../skyrim/ai/package-schedules.md#a-walk-whose-path-fails).
`PackageProcedure+FailedWalk.swift` holds the rules. The blocked wait counts game hours on the world
clock. A Wander counts as near its area when the actor stands inside the radius. Any other kind
fails, and its step then follows the rule of [a step that
fails](../../skyrim/ai/package-steps.md#a-step-that-fails).

A condition OpenSky cannot answer is false, with a reason. So an actor whose package depends on
such a condition will not pick it. Example: Heimskr's jail package before the siege of Whiterun.

When packages move actors, they will use the same movement path that already updates trigger
volumes, so triggers see the actor with no extra code.

## Scene packages

A scene's package action holds an actor ([scenes](../dialogue/scenes.md#package-actions)). While it
holds one, the selector picks once from the action's packages, and makes no pick from the actor's
`PKID` list. When the action lets go, the actor picks from its own list again. `OffscreenSchedule`
holds the scene package of an unloaded actor. The package and its steps go with the actor when its
cell loads or unloads.

In a fight the steps of a scene package wait, and they go on after it. A dead actor runs none of
them, so a body that comes to rest does not count as the end of a walk. A save does not hold the
package. A load and a new game take every package away, and a scene that is still running gives its
package again.

A procedure's place is the package's first location input (`PLDT`). OpenSky can place these kinds:
near a reference, in a cell (the cell reference), a reference alias of the scene's quest, a location
alias (the marker of its location), near the actor itself, where the package started, the actor's
editor location, and near the reference that another data input names. The `move` command goes to
the NPC mover. The mover's arrival or give-up ends the move. A move that cannot start for another
reason, such as no path, fails the machine.

A move over the [limit of path requests in a
frame](../../skyrim/ai/package-schedules.md#a-walk-whose-path-fails) waits in a queue, asked again
on each tick: scene and alias walks first, then the others in the order they asked. A waiting move
searches no path.

The action is done when the package ends, at the first success of a step with `FNAM`
([rules](../../skyrim/dialogue/scene-package-actions.md#the-end-of-the-action)).

### The player in a scene package

The player has no NPC mover. After a script calls `SetPlayerAIDriven(true)`, a scene package can
hold the player too, with the base `Player` (`NPC_` 0x000007). A move finds a navmesh path, as an
NPC's move does, then turns the view to each waypoint and holds forward. The player's own capsule
and walk speed carry the player. A static-pathing patrol walks the player along its smoothed curve,
with full collision, as an NPC's does ([static-pathing patrols](static-pathing-patrols.md)). Arrival
within 40 units of the last waypoint ends the move. `MQ101` uses this after the cart ride: Scene4
walks the player to `MQ101PlayerMoveLineMarker1`, then sets stage 75, which opens the race menu.

## In a save

A save keeps the running steps of each actor, loaded or not, in the
[`PKRN` chunk](../formats/save-actor-chunks.md#pkrn-places-in-packages). A patrol keeps its marker
and its direction, a Wait its seconds, and an Acquire the list it goes through and its place in it.
The [`PKTR` chunk](../formats/save-actor-chunks.md#pktr-trees-of-packages) has the rest of the tree:
a step that is over and stays, the steps that wait behind it, what a Random ran, the counts of a
UseWeapon, and each sandbox with its list, weights, activity, and hours.
An unloaded actor also keeps its path and the time of its last update. After a load the actor goes
on from its saved place when it picks the same package first, and no begin fragment runs. It starts
its package again when the tree has another number of steps, and when a scene gave the package,
because the scene gives it a moment later.

A sandboxing actor reserves its seat again and does the rest of the hours there. Behind the loading
screen it is [put on the seat](../../skyrim/world/furniture-instant-entry.md) at once. An unloaded
actor asks for a new path when no route joins the points of the saved one.

A load first drops every walk of the old world without a write. A walk that ended later would put
its actor back where it was before the load.

## Alias packages

The order of the [aliases](../../skyrim/ai/package-schedules.md#alias-packages) that hold an actor
is kept while the actor is registered. It is not saved: after a load, and when the actor goes
between the loaded and the unloaded side, aliases of equal priority start in the order of their
quest and alias IDs. A spectator, a witness of a dead body, or a warning guard without a valid
override package goes on with its normal pick.

OpenSky reads the markers from the plugins, so a path can go through cells that are not loaded.

## When a walk ends

In OpenSky, a walk that ends reports its rest pose after the movement runtime stored its own state,
so a listener may start the next move at once, as a patrol does at each marker. A report during the
runtime's update would be overwritten by that update's older copy.

Something else can stop a walk while the package runs on, such as the end of a fight. The package
keeps the points of that walk. It asks for them again when it is picked again and the pick gives the
same package.

## Travel arrival

A Travel whose radius is above the base radius of its place ends where the actor enters that radius,
less 1 unit. Any other Travel walks to the centre. At a heading marker or an idle marker it stops
the actor and asks once for a turn to the marker's heading.

OpenSky ends a walking Travel in its area on the actor's tick. A shopkeeper unlocks once the shop is
loaded and she stands in the Travel's area ([in OpenSky](../actors/unloaded-actors.md)).

## Actors far from the player

OpenSky puts an unloaded persistent actor at its package's place once per low-level update, and has
it step out of its house door when the place is loaded.

## Walking into another cell

An actor that walks into another cell moves into that cell's references, the way `MoveTo` moves one
([reference identity](../core/reference-identity.md#moved-references)). The cell it left is rebuilt
without it. Until both cells are rebuilt it is in neither. It then keeps its package and its horse,
however long the builds take: OpenSky asks whether the loaded scene of its cell is older than the
newest change to that cell. Any other actor that is missing from the loaded cells was disabled or
stands in an unloaded cell, and leaves the package runtime at once. A vehicle follower, such as a
cart, moves in the same way ([vehicles](../world/vehicles.md)).

A script can disable an actor and enable it again before the cell is rebuilt, so the actor never
goes missing. A step before the packages reads such actors from the journal of the world state. Once
the cell build with the enable has landed, it resets each one: its flight, idle, furniture,
behaviour graph, and package. The actor then counts as newly loaded ([the
rule](../../skyrim/world/furniture-instant-entry.md#an-exterior-cell-that-attaches)). The build
stands for the 3D that the game queues. A dragon loads for one second instead, which is OpenSky's
choice, because its cell can be built sooner than its scene moves on. Alduin at the Helgen tower
needs this: his scene gives him the perch package a few frames after his enable
([phases](../../skyrim/dialogue/scenes.md#one-phase-frame-by-frame)).

OpenSky's choices: a line with no voice length lasts 3 s. A follower whose Morality cannot be
read is treated as Morality 3, so it commits no crime.
