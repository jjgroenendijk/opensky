---
type: Game Behaviour
title: Runtime navigation
description: How the game searches a navmesh path: the triangle cost rules, avoid zones, obstacles,
  doors, passes, the speed of a walking actor, blocked walks, and what a failed path does.
tags: [engine, world, navigation, navmesh, streaming, pathfinding, rendering, overlay]
---

# Runtime navigation

## Search

The costs here are for walks outside a fight. A fighter has [its own search](combat-path-search.md).

The game puts a start or goal only on a triangle that holds it in X and Y, nearest in height, and
joins a point beside the navmesh through its open edges with a ground walk ([paths off the
navmesh](navigation-off-mesh.md)).

A-star search runs over triangles, with the game's cost for a step:

- A step costs the flat distance (X and Y only) between the centres of the two triangles, times
  the factors below.
- Width: the factor is (1 + clamp(1 - L / 512, 0, 1)) x 0.5, where L is the flat length of the
  edge crossed (`fMaxEdgeLength`). An edge of no length gives 1, and an edge of 512 units or
  more gives 0.5. So a path likes wide passages.
- Each cost rule is a triangle flag with an inside factor and a crossing factor. A step into a
  triangle takes the crossing factor when the two triangles differ in the flag, either way, and
  the inside factor when the target triangle has the flag. Both can apply to one step.
- Preferred: a step into a preferred triangle (flag `0x40`) costs 0.01 times
  (`fPreferredTriangleMultiplier`); its crossing factor is 1. Roads are preferred, so an NPC
  walks far along a road before it cuts across open ground.
- Water (flag `0x200`): the inside factor is 4 (`fWaterTriangleCostMultiplier`) and the
  crossing factor 5 (`fWaterTriangleCrossingCostMultiplier`). So a step from land into water
  costs 5 x 4 = 20 times, water to land 5 times, and water to water 4 times. A path swims only
  where walking round is far longer. These factors apply only to an actor that can both walk
  and swim.
- A ledge down (edge link type 2) costs as a plain step, and the path is split there for the
  jump. A ledge up (type 1) and any other link type are never crossed.
- A large actor, with a path radius above 80, cannot enter a "no large creatures" triangle.
- The estimate to the goal is the straight distance times 0.01.
- The triangle with the smallest total goes first. Of two equal totals the newer one goes first. The
  edges of a triangle are tried in their order in the file. So the result is
  the same every time.

Example: two triangles with centres 100 units apart share an edge 256 units long. The width
factor is (1 + 0.5) x 0.5 = 0.75, so the step costs 75. Into a preferred triangle it costs 0.75.

A request can ask to avoid preferred triangles. The inside factor is then 3
(`fAvoidPreferredTriangleMultiplier`) and the crossing factor 10
(`fAvoidPreferredTriangleCrossingMultiplier`), in place of 0.01 and 1. So a step into a preferred
triangle from outside costs 10 x 3 = 30 times, preferred to preferred 3 times, and preferred to
plain ground 10 times. A race with `DATA` flag
`0x80000000`, such as the mammoth and the giant, asks for this
([RACE DATA](../formats/race-data.md)).

More rules of the search:

- Who may enter water: an actor that cannot walk (race `DATA` without `0x100`) enters only water
  triangles. An actor that can neither swim nor fly (race `0x80`) never enters one. The water
  factors above apply only to an actor that can walk and can also swim or fly. Only the triangle
  a step enters is tested, so an actor that cannot swim and starts on water can walk out onto
  land, but not into another water triangle. An actor can swim when an actor flag says so, when
  its race has Swims (`0x40`) without Walks and without Flies, or, out of combat, when its race has
  Swims and its package has Allow Swimming (`PKDT` `0x40000`). A race without `0x40` never swims.
  Example: `CartHorseRace` (`DATA` `0x508908`) walks and does not swim, so water is closed to it.
- Crossing a triangle edge on the request's list of bad edges costs 100 times
  (`fBadTriangleMultiplier`). The list starts empty. The game fills it between two passes, when the
  walker does not fit through the corridor ([when the walker does not
  fit](path-fitting.md#when-the-walker-does-not-fit)).
- An avoid zone of radius r multiplies the cost of a step by 1 + (1 - d²/r²) x the zone's cost,
  summed over the zones with d below r. d is the 3D distance, height included, from the centre of
  the triangle the step moves to (the mean of its three vertices). A sphere zone measures d to its
  centre, a capsule zone to the nearest point of its segment. A zone of radius 0 or less adds
  nothing. A zone never closes a triangle here, so a path can always cross it. The walker's own
  radius is not added; its width counts later, when the [path is fitted](path-fitting.md) through
  the corridor. There every zone is a circle that the line goes round, on either side. A soft one
  can also be crossed at an extra cost. Example: an actor of radius 30 gives a zone of radius 41
  and cost 24. A step to a point 20 units from its centre costs 1 + (1 - 400/1,681) x 24 = 19.3
  times as much.
- A request can carry a largest radius round a point; a triangle beyond it is closed. The default is
  no limit. In a fight, [the combat area](combat-path-search.md#limits) sets it.
- Before any navmesh search, the game walks three lines across the navmesh from start to goal,
  unless the request has avoid zones or the goal asks for a facing ([the straight-line
  check](navigation-off-mesh.md#the-straight-line-check)). When all pass, no search runs. The lines
  do not look at [stuck spots](path-fitting.md#stuck-spots), and they do not ask the lock and owner
  check below. A combat request asks it on the middle line.
- When the goal is not reached, the game keeps a path to the triangle with the smallest estimate to
  the goal, the first one found on a tie, and reports a failure. A request runs 1 to 5 passes, 3 by
  default, but only two sets of navmeshes exist. Pass 1 searches the loaded navmeshes of the
  navmesh-level route; when there are 3 or fewer (`uiSmallNavmeshInfoPathSC`), the loaded navmeshes
  round the start and the goal are added. Pass 2 searches every loaded navmesh. A later pass finds
  no navmesh and fails. A pass 1 failure with no triangles, or with a partial path too far from the
  goal, moves on to pass 2. A stretch of the route over navmeshes that are not loaded is a straight
  line. On the last leg of the route only, the one that ends at the goal and not at a door, a failed
  pass whose path ends less than 180 units above or below the goal is used:
  - within the goal radius across, the goal moves to the path's end, and the actor arrives there;
  - within the goal radius plus 256 units across, the path is used and the goal stays, so the
    actor stops up to that far short.

  Otherwise the next pass runs, or the path fails. Example: with a goal radius of 64, a path
  ending 200 units away across and 40 units below is used, because 200 < 320 and 40 < 180.
- A triangle with the obstacle flag is closed, unless the request allows obstacles and has an
  obstacle handler. Requests allow obstacles by default; an option turns that off, and every actor
  request turns it off when the race never opens doors (`DATA` `0x100000`). A new request has no
  handler. With one, the handler is asked once for each obstacle on the triangle, in order: the
  first refusal closes the step. The costs it returns are added together; for the door check each
  passing door adds 1, or `fMinimalUsePathingCost` (409,600) for a Minimal Use door. The sum is
  added after the preferred and water factors and before the bad edge, avoid zone, extra distance,
  and width factors, so those multiply it. A flagged triangle with no obstacle left passes for free.
  Which triangles are flagged is on [navmesh obstacles](../formats/navmesh.md#the-cut).
- An obstacle stores only its reference's FormID. An ordinary actor request runs the lock and
  owner check below on the obstacle's own reference, door or not. A race that never opens doors
  sets no handler, so its requests treat every obstacle triangle as closed.
- The lock and owner check, for a navmesh door and for an obstacle, refuses a missing reference, a
  request with no actor, a door with the reference flag Inaccessible (`0x100`), and a disabled
  reference (`0x800`); it has no deleted test. An owner match (the actor, or its faction at the
  needed rank) then passes whatever the lock. Otherwise no lock or an unlocked lock passes, and a
  locked one passes when the actor carries the key or owns the lock. A lock that requires a key is
  refused, and any other lock is refused too, unless a mark that the actor may unlock it is set.
  Only a guard on the game's own alarm package has that mark, and it passes any lock with a level
  below 255, so not one that needs a key. Each passing obstacle costs 1, and a Minimal Use door
  409,600, unless the request is checked as the player.
- An actor that follows the player is checked as the player: the lock test uses the player's keys
  and factions, and a Minimal Use door has no extra cost. Only the target of the two follow
  procedures counts, from their start to their end. The combat target and the target of another
  package do not count. The actor must be alive, enabled, and not restrained, and most likely not
  paralysed. One more kind of procedure switches this off; which one is not known. It holds for
  every ordinary request of the actor. A combat request always checks the actor itself. Example: a
  follower opens a door on its route when the player has the key.
- A fighter that searches for a lost target refuses every obstacle that is not a door, and every
  door whose base has Do Not Open in Combat Search (`DOOR` `FNAM` `0x20`). Other combat requests use
  the ordinary check.

The game's triangle search never crosses a load door. A search over whole navmeshes plans the doors
first ([how the game uses an entry](../formats/navmesh.md#how-the-game-uses-an-entry)). A door costs
3 times the two legs to and from the door, and not the jump between them.

## Doors on the path

A path stores only load doors, each at the end of a leg. No path has a mark or a point at any other
door. The walker finds such a door with a small box on the path ahead of its body:

- The box sits at the braking distance plus half the actor's length. It never goes past the path's
  end, and is cut short before a ledge jump.
- The braking distance is v² ÷ (2 × d). v is the walker's speed now. d is the forward run speed of
  its movement type divided by the deceleration rate of its race, where a rate of 0 counts as 1.
  With a d of 5 or less the distance is 0.
- It is a cube turned by 45°. Its half edge is 0.4 x the actor's width, divided by the square root
  of 3, so about 0.23 x the width. Its bottom is about a quarter of the actor's height above the
  path.
- The width and the length are the X and Y sizes of the actor's box times its scale, at least 32.
  The height is that of the box times the scale, or 128 without one.
- At most 2 boxes are tested per frame, for all actors together. The others wait.

Every loaded actor on an ordinary path runs this test: on a package walk, in a fight, and as a
follower. An actor on a static path, moved by a script, in flight, unloaded, or under the player's
control does not.

| Door in the box | Result |
| --- | --- |
| Closed, and the lock and owner check passes | The actor uses the door at its next update, without the activate action. It waits while the door opens, then goes on |
| Closed, and the check or the request refuses doors | The door stays closed. The walk ends only when the actor is within its goal radius. Else it goes on, most likely until the [stuck check](failed-paths.md#the-stuck-check) |
| Open | A new path to the same goal is planned, unless the actor is within its goal radius |
| Opening or closing | The door is not used. The same test of the goal radius runs |
| A load door | This test never uses it |

While it waits, the actor plans no speed and keeps its facing. The wait lasts as long as the door's
open animation, with no time limit and no other test. A door without an animation holds the actor
for about one update. When the door is closed again after the wait, the next test uses it again, as
often as needed.

An open door gives a new path at every test, because the actor does not remember the door. No test
runs while the new path is worked out. When the request for it cannot start, the path fails.

Example: a straight path leads an NPC through a locked door it has no key for. The line check does
not see the door. The box test refuses it, and the NPC pushes against it until its walk fails.

## NPC path following

- A walker follows [a smooth curve through the points of its path](following-a-path.md), and slows
  down in tight bends. A new path during a walk starts along the present heading.
- A walker moves only along its facing, so a horse cannot step sideways. It turns at its movement
  type's rotate speed (`Horse_Default_MT`: 90 degrees a second in place at a walk, 270 at a run),
  else `fActorDefaultTurningSpeed` (6.2832).
- At the start of a path a walker may play a start-moving idle in place of the turn in place
  ([start-moving animation](static-pathing-patrols.md#start-moving-animation)).
- A package whose "preferred speed" flag (`PKDT` general flag `0x2000`) is set picks the gait: walk
  and fast walk walk, jog and run run. This is applied only while the actor is at the High [process
  level](ai-process-levels.md) ([the speed of an unloaded
  actor](../actors/unloaded-actors.md#the-speed)). Example: Lokir's escape package in the opening
  sets the flag and run.
- A gait's speed is the forward walk or run of the movement type (`MOVT` `SPED`) that the actor's
  graph state names: `iState` 60 is `iState_HorseDefault`, so a horse uses the `MOVT` named
  `HorseDefault`, walk 125.11 and run 450. Without a graph state, the race's own walk type
  (`RACE` `WKMV`) is used, then the default `NPC_Default_MT`, walk 80.1 and run 370 ([actor state
  graph](../animation/actor-state-graph.md#how-the-game-picks-istate)).
- A race can replace a type's speeds: an `MTYP` with a `SPED` after it in the `RACE` record gives
  that race its own speeds for that type. Example: `ChickenRace` walks `Chicken_Default_MT` at
  34.71 and runs at 251.94.
- The speeds of an actor with a body are multiplied in this order. An actor without one uses the
  plain numbers:
  1. the actor's scale times its [height](../actors/actor-resolution.md#height);
  2. the size of `SpeedMult` over 100, where 0 counts as 100;
  3. on a run only, the worn weight share of walk mode. The run
     never drops below the walk. Example: a run of 450 and a walk of 125 at share 0.7 give 315.
  An actor that cannot run walks instead. The player cannot run over its carry weight. An NPC
  has no carry weight check.
- The game blends the speed s
  between gaits, with W the walk and R the run: s up to 1 gives s × W, s from 1 to 2 gives (2 − s) ×
  W + (s − 1) × R, and above 2 gives (s − 1) × R. Fast walk is 1 +
  `fFastWalkInterpolationBetweenWalkAndRun` and jog 1 + `fJogInterpolationBetweenWalkAndRun`.
  `Skyrim.esm` sets them to 0.15 and 0.65, so fast walk is 1.15 and jog 1.65. Example: a horse
  with walk 125.11 and run 450 at fast walk moves 0.85 × 125.11 + 0.15 × 450 = 173.84 units a
  second.
- The game changes an actor's speed toward its goal at a bounded rate: each frame by at most dt
  times the acceleration, or dt times the deceleration when it slows. The race's acceleration and
  deceleration rates (`RACE` `DATA`) divide these; a rate whose size is at most 0.0001 counts as
  1. In combat, `fCombatPathingAccelerationMult` and `fCombatPathingDecelerationMult` (2.0) then
  multiply the result, so a race with rate 0 changes speed twice as fast in combat.
  Nord and horse races have rate 1. The base rate, in units per second squared, is the larger of
  the actor's run speed and its current speed. Example: run speed 370 gives 370 with race rate 1,
  and 92.5 with race rate 4.
- A turn toward a point stops within the allowed error of its kind, 5 degrees for most
  ([turns on the spot](path-animations.md#turns-on-the-spot)). In combat it is the aim angle
  tolerance of the race, at least 1 degree, and the turn accelerates at
  `(1 / angular acceleration rate) * fCombatPathingRotationAccelerationMult` (2.0), where a rate
  of at most 0.0001 counts as 1 before the 2.0, and turns at
  `fCombatPathingNormalizedRotationSpeed` (2.25).
- A race with `DATA` flag `0x200` is immobile: AI movement never starts for it, and movement
  and teleport code treat it as unable to move.
- While an actor flies, path requests use the race's flight radius times its scale.

## Blocked walks

The game checks a walker that cannot go on in three ways. None of them ends the package, but a Use
idle marker procedure fails when its path fails ([what each procedure
does](package-schedules.md#a-walk-whose-path-fails)).

- Steering by velocity obstacles, for a walker of a race with flags 2 `0x1` while
  `bUseVelocityObstacles:Pathfinding` is on. It turns the walker aside from moving actors, or
  stands it still, and only it builds blocked time ([velocity obstacles](velocity-obstacles.md)).
  Such a walker skips the start turn when walking along the path would hit a watched actor within
  1 s: it walks at once and the steering takes over.
- Other actors. While `bUseActorAvoidance` is on, the walker watches the nearest actors, at most
  `iMaxActorsToAvoid` (10). It watches an actor whose centre lies within its speed times
  `fAvoidanceTimeDelta` (3 s), kept between `fMinAvoidanceRadius` (256) and `fMaxAvoidanceRadius`
  (512), plus the walker's half length, plus that actor's radius. An actor slower than 5 units a
  second counts as standing. When a path is planned again, every watched actor that passes the
  priority test gets an avoid zone, not only the one in the way: its radius plus
  `fAvoidNodeRadiusAdd` (11), cost `fAvoidNodeCost` (24). While the walker steers by velocity
  obstacles, an actor faster than 5 units a second gets no zone. A walker that steers by velocity
  obstacles plans again when an actor near its path stops or is first seen standing, and when a
  standing actor with a zone starts to move. Any other walker plans again when it first sees the
  actor, when the actor starts or stops, and, while the actor stays in the way, once more than 1 s
  has passed since the last plan for it. An actor is in the way when the nearest point of the path
  ahead is closer, in 3D, than the walker's half width plus the actor's radius. The end point of
  the path does not count, and nothing is done when the path left is not longer than the walker's
  half length. Only one path request runs at a time ([sizes and
  timers](#sizes-and-timers-of-the-actor-check)). Each zone is a sphere at the actor's place at
  that moment. It belongs to the new path request and does not move. Without velocity obstacles a
  walker held by actors is never reported blocked.
- The [stuck check](failed-paths.md#the-stuck-check), for a walker that something else holds. A cart
  is not an actor, so a horse on a navmesh path behind a cart meets this check. A cart never cuts
  the navmesh, moving or parked, because its base record has no obstacle flag. Its horse and the
  people on it are actors, so they get avoid zones when they stand.

### Actors that a walk leaves out

Some walks ignore one actor in both actor checks. It gets no avoid zone, the steering does not see
it, it builds no blocked time, and it never causes a new plan:

| Walk | Ignored actor |
| --- | --- |
| Follow | The followed actor |
| A walk to greet or talk to somebody | That person |
| A fighter's path | The target |
| A ridden horse | Its rider |
| [A walk to a mount](../world/npc-riding.md#the-walk-round-the-mount) | The mount |

### Sizes and timers of the actor check

The sizes come from each actor's bounding box times its scale:

| Size | Value |
| --- | --- |
| Half width of the walker | Half the box's x size, where the x size is at least 32 |
| Half length of the walker | Half the box's y size, where the y size is at least 32 |
| Radius of the other actor | Half the larger of its x and y sizes, at least 16 |

The list of watched actors is made new at each update. An actor out of range, or no longer among the
nearest 10, is dropped at once with its timer, and counts as new when it comes back. The whole list
is emptied when the path ends, fails, or is cleared.

The watch timers and the stuck timer run only while a path is followed and no plan runs. A new path
empties the window of the stuck check. The walker keeps following the old path while a plan runs.
When the search fails, the old path is dropped, the list is emptied, and the walk fails. Only a
request that allows a partial path then uses one, when it has at least 2 points. An ordinary request
of an actor allows it. Requests of the Acquire procedure, of combat, and of a walk to a mount do
not.

### Paths that skip the checks

No check and no failure count runs for a Patrol with static pathing. It even ignores its
off-path report at 5 walker radii ([static-pathing patrols](static-pathing-patrols.md)).

The two actor checks do not run when the path left is not longer than half the walker's length. The
stuck check does not run within about half the walker's radius of the path's end. A search that
finds no route also fails the path, unless its partial path is used ([search](#search)). A walk
has no overall time limit. Repeated failures at one spot lead to the fallback in
[a walk whose path fails](#a-walk-whose-path-fails).

A navmesh Patrol procedure does not fail when its path fails. On a later update it asks for a new
walk to the same point. It does not skip the point and does not turn back, so a blocked horse stands
and pushes against what blocks it. A point is reached when the path completes, or when the walker is
within the patrol radius plus 50 units across and about 180 units up or down. A walker blocked just
short of a point therefore goes on. A patrol fails only when its start reference, its point list, or
its current point cannot be found. A running or resumed patrol keeps its points and its place along
them. A new package starts at the start point, or at the nearest point when Start At Nearest is set.
Riders and towed carts have no rules of their own.

Example: in the Helgen opening the second cart's horse reaches the first cart, which waits at
the gate. Its patrol has static pathing, so it makes no avoid zone and plans no path: it stands
behind the cart and pushes until the way is free.

## Off the path

A walker more than 5 times its radius from its path is off it. It drops the path and asks for a new
one, from where it stands to the same goal, unless a request already runs. When that request cannot
start, the path fails. The distance is flat for a walker while
the path is within 180 units above or below it, and 3D for an actor that swims or flies.
It is measured from the nearest point the walker has found on its path. That point only moves
forward: the search goes on to the next leg only when the best distance so far is 10 units or more.
Example: a person of radius 20 is pushed 110 units off the path. That is more than 100, so a new
path is planned. A static path ignores this ([following the
curve](static-pathing-patrols.md#following-the-curve)).

## A walk whose path fails

The game counts the path failures of an actor at about one spot. At the third one it plans a
fallback, which can end in a jump of the actor ([when a path fails](failed-paths.md)).

### What the procedures do

A patrol walks to the same point again ([blocked walks](#blocked-walks)). A static-pathing
patrol never counts a failure ([static-pathing patrols](static-pathing-patrols.md)). The
Activate procedure plans the path again on later updates, with no time-out
([activate procedure](activate-procedure.md#a-blocked-path)). A travel package does not end: it
waits 0.02 game hours and asks again. The other procedures are on the [package
schedules](package-schedules.md#a-walk-whose-path-fails) page.

## What the game does the same way

The game also jumps only at ledge links: it has no jump over a gap or an obstacle the navmesh
does not link. Its jump uses `fLedgeJumpHeightBuffer` (16). A swim also follows the navmesh,
which covers water surfaces with water triangles, so an NPC crosses open water only where that
navmesh exists. The game splits a path at each ledge down and at each land and water crossing.

The game has a store per follower for the player's swim path, so a follower with no water navmesh
can swim after the player. How the game fills and uses it was not traced.

## The height of the ground

The land height under an actor is:

| Place | Height |
| --- | --- |
| A cell with a `LAND` record | The land triangle under the point, also in a quad that `XCLC` hides |
| An outdoor cell without `LAND` | The world's default land height (`WRLD` `DNAM`), or the parent's when the world uses it |
| No world found | -2048 |
| Indoors | None |

- A player who arrives outdoors below land height plus 32 is put at land height plus 32, and then
  settles in up to 100 body steps. A world without landscape leaves out the first part.
- In every update, an actor outdoors whose feet are more than 30 units below the land is put on the
  land height when nothing supports its body, it is not knocked down, and its own movement
  controller moves it. A world without landscape uses -2048 here. Example: an actor that stands on
  the floor of a cave below the land stays there, and one that jumps there is put on the land.
- A point that a package takes from an outdoor cell is raised to the land height when it is lower,
  and to the water height in a cell with water. In a cell that is not loaded the default land height
  is used. The point is made once and is not raised again when the cell loads ([the point of an "in
  cell" location](npc-door-travel.md#the-point-of-an-in-cell-location)).
