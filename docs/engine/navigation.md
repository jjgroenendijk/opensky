---
type: Subsystem
title: Runtime navigation
description: The loaded navmesh graph, path search and the funnel, when a path is replaced,
  NPC path following, the movement cap, and the world-space debug overlay.
tags: [engine, world, navigation, navmesh, streaming, pathfinding, rendering, overlay]
---

# Runtime navigation

Navigation turns the decoded [navmesh](../formats/navmesh.md) into a graph that can be searched,
and moves NPCs along the paths it finds. The graph follows [cell streaming](cell-streaming.md).

## Loaded graph

The cell builder decodes each cell's `NAVM` records on its background queue. The cell scene owns
them. When a scene loads or is rebuilt, its navmeshes are added. When it leaves, its geometry and
doors are removed at once. This is the same rule physics uses.

A triangle is named by the pair (`NAVM` FormID, triangle index). Neighbors inside a navmesh come
from the triangle. An edge-link flag sends the neighbor through the navmesh's edge link table
instead. Such a link counts only while the other navmesh is loaded too, so a cell border never
leaves a path pointing at nothing. A neighbour value of -1 is no neighbour, with or without the
flag. Deleted triangles and triangles with zero area are never used.

Door links are indexed by door reference. A pair of doors joined by `XTEL` becomes a teleport link,
but only while both door scenes are loaded.

## Search

A query puts its start and target feet onto the nearest valid triangle, measured in XY, and takes
Z from that triangle's plane. The nearest point can be on a face or an edge. The search reaches at
most 256 units and reports a miss instead of using far geometry. Equal distances are broken by
triangle ID.

A start or target with no triangle in that reach falls back to the highest walkable triangle
straight below it, within 1 unit in XY. An actor placed in the air, such as a creature placed at a
jumping player, then paths from the ground below. Its mover starts at the placed height, and the
character controller's gravity brings it down while it walks. Example: a creature placed 460 units
above the navmesh lands in under a second and walks to its target. A point with no navmesh below
it still misses.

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
- Ties are broken by total estimate, then remaining estimate, then triangle ID. So the result is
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
- A triangle on the request's list of bad triangles costs 100 times (`fBadTriangleMultiplier`).
- An avoid zone of radius r multiplies the cost of a step by 1 + (1 - d²/r²) x the zone's cost,
  summed over the zones with d below r. d is the 3D distance, height included, from the centre of
  the triangle the step moves to (the mean of its three vertices). A sphere zone measures d to its
  centre, a capsule zone to the nearest point of its segment. A zone of radius 0 or less adds
  nothing. A zone never closes a triangle, so a path can always cross it. The walker's own radius is
  not added; its width counts later, when the path is fitted through the corridor. Example: an actor
  of radius 30 gives a zone of radius 41 and cost 24. A step to a point 20 units from its centre
  costs 1 + (1 - 400/1,681) x 24 = 19.3 times as much.
- A request can carry a largest radius round a point; a triangle beyond it is closed.
- Before any navmesh search, a straight line from start to goal is tried when the request has
  no avoid zones (`bUseStraightLineCheckFirst`). When it is clear, no navmesh search runs.
- When the goal is not reached, the game keeps a path to the triangle with the smallest
  estimate to the goal, the first one found on a tie, and reports a failure. A request runs 1 to
  5 passes, but only two sets of navmeshes exist. Pass 1 searches the loaded navmeshes of the
  navmesh-level route; when there are 3 or fewer (`uiSmallNavmeshInfoPathSC`), the loaded
  navmeshes round the start and the goal are added. Pass 2 searches every loaded navmesh. A
  later pass finds no navmesh and fails. A pass 1 failure with no triangles, or with a partial
  path too far from the goal, moves on to pass 2. A stretch of the route over navmeshes that are
  not loaded is a straight line. On the last leg of the route only, the
  one that ends at the goal and not at a door, a failed pass whose path ends less than 180 units
  above or below the goal is used:
  - within the goal radius across, the goal moves to the path's end, and the actor arrives there;
  - within the goal radius plus 256 units across, the path is used and the goal stays, so the
    actor stops up to that far short.

  Otherwise the next pass runs, or the path fails. Example: with a goal radius of 64, a path
  ending 200 units away across and 40 units below is used, because 200 < 320 and 40 < 180.
- A triangle with the obstacle flag is closed, unless the request allows obstacles and has an
  obstacle handler. Requests allow obstacles by default; an option turns that off, and every
  actor request turns it off when the race never opens doors (`DATA` `0x100000`). A new request
  has no handler. With one, the handler is asked once for each obstacle on the triangle, in order:
  the first refusal closes the step. The costs it returns are added together; for the door check
  each passing door adds 1, or `fMinimalUsePathingCost` (409,600) for a Minimal Use door. The sum
  is added after the preferred and water factors and before the bad triangle, avoid zone, extra
  distance, and width factors, so those multiply it. A flagged triangle with no obstacle left
  passes for free. Which triangles are flagged is on
  [navmesh obstacles](../formats/navmesh.md#the-cut).
- An obstacle stores only its reference's FormID. An ordinary actor request runs the lock and
  owner check below on the obstacle's own reference, door or not. A race that never opens doors
  sets no handler, so its requests treat every obstacle triangle as closed.
- The lock and owner check, for a navmesh door and for an obstacle, refuses a missing reference,
  a request with no actor, a door with the reference flag Inaccessible (`0x100`), and a disabled
  reference (`0x800`); it has no deleted test. An owner match (the actor, or its faction at the
  needed rank) then passes whatever the lock. Otherwise no lock or an unlocked lock passes, and a
  locked one passes when the actor carries the key or owns the lock. A lock that requires a key
  is refused, and any other lock is refused too, unless a mark that the actor may unlock it is
  set; that mark starts cleared. Each passing obstacle costs 1, and a Minimal Use door 409,600,
  unless the request is checked as the player, as for an actor whose target is the player.
- A combat request refuses every obstacle that is not a door, and every door whose base has Do Not
  Open in Combat Search (`DOOR` `FNAM` `0x20`).

OpenSky differs from these rules in some ways:

- It has no list of bad triangles, no largest radius, and no straight-line check first.
- Its route over whole navmeshes stops only at the goal's navmesh, with no road-marker stop, no
  search back from the goal, and no join through `NVPP` paths. Between two spaces the estimate is 0.
- A goal on an unloaded navmesh must lie in the start's worldspace; its navmesh is that of its
  exterior cell whose centre is nearest it. A navmesh loading on its way plans it again.
- Only a door that opens with `Open` and `Close` sequences flags triangles. Its area comes from
  its base's bounds (`OBND`), not from its collision box.
- A request is a combat request while the actor is engaged in combat. An actor whose target is
  the player is checked as itself. The lock check refuses a deleted reference, and has no lock
  owner test.

Doors differ too. The game's triangle search never crosses a load door. A search over whole
navmeshes plans the doors first ([how the game uses an entry](../formats/navmesh.md#how-the-game-uses-an-entry)).
OpenSky has every loaded navmesh in one graph, so its triangle search crosses a teleport door
itself. A door costs 3 times the two legs to and from the door, as in the game, and not the
jump between them. With a teleport door in the graph the estimate is 0, because a door can be
a shortcut through space. Without preferred triangles in the graph, the estimate is the
distance times 0.5, the lowest factor a step can then have. Both keep the same best path and
search fewer triangles.

The search reuses its heap and tables between queries.

The path holds its waypoints, its door crossings, the nodes searched, and the triangle count. It
also keeps the state of the cells it passes and the original target, to tell when it is out of
date.

## Funnel

The corridor's shared edges become portals. Each portal end moves inward by the capsule radius. A
portal narrower than two radii shrinks to its middle point. The funnel algorithm then pulls the
shortest line through the portals. A door ends the current funnel part, adds the door point, and
starts a new part at the paired door. A ledge does the same: the funnel part ends at the edge
middle, and the next part starts at the landing point.

## Replacing a path

A path is current while every cell on it has the same state as when it was found, and the target
has moved less than 64 units. An unload, a rebuild, or a larger target move queues a new search.
Requests merge per follower and keep their order. At most two are run per frame. Direct queries
for user actions and inspection are not limited.

## NPC path following

At most eight NPCs move at once. A mover exists only after a path is found. An actor with no
target has no capsule, controller, or work.

Each mover has a standard actor capsule and its own walk controller. It uses the same 120 Hz steps,
terrain, collision, slope rules, and sliding as the player ([walk mode](walk-mode.md)). A
long frame is clamped to 100 ms, so it cannot jump.

- A walker moves only along its facing, so a horse cannot step sideways. It turns at its movement
  type's rotate speed (`Horse_Default_MT`: 90 degrees a second in place at a walk, 270 at a run),
  else `fActorDefaultTurningSpeed` (6.2832). OpenSky turns at most one full turn a second.
- It sends the same movement intent the player does: forward, with a gait. A package whose
  "preferred speed" flag (`PKDT` general flag `0x2000`) is set picks the gait: walk and fast walk
  walk, jog and run run. Example: Lokir's escape package in the opening sets the flag and run.
  Without the flag, a leg longer than 512 units runs and a shorter one walks.
- An NPC has only the walk and run gaits, so jog plays the run and fast walk the walk. Their speed
  sits between the two, as the blend below gives.
- [WARNING] The 512-unit rule is OpenSky's choice; the game's default speed rule is not documented.
- A gait's speed is the forward walk or run of the movement type (`MOVT` `SPED`) that the actor's
  graph state names: `iState` 60 is `iState_HorseDefault`, so a horse uses the `MOVT` named
  `HorseDefault`, walk 125.11 and run 450. Without a graph state, the race's own walk type
  (`RACE` `WKMV`) is used, then the default `NPC_Default_MT`, walk 80.1 and run 370 ([actor state
  graph](actor-state-graph.md#how-the-game-picks-istate)).
- A race can replace a type's speeds: an `MTYP` with a `SPED` after it in the `RACE` record gives
  that race its own speeds for that type. Example: `ChickenRace` walks `Chicken_Default_MT` at
  34.71 and runs at 251.94.
- The speeds are multiplied in this order:
  1. the actor's scale times its [height](actor-resolution.md#height);
  2. the size of `SpeedMult` over 100, where 0 counts as 100;
  3. on a run only, the worn weight share of [walk mode](walk-mode.md#speed). The run
     never drops below the walk. Example: a run of 450 and a walk of 125 at share 0.7 give 315.
  An actor that cannot run walks instead. The player cannot run over its carry weight. An NPC
  has no carry weight check.
- An NPC's weapon counts as drawn while it fights. The game blends the speed s
  between gaits, with W the walk and R the run: s up to 1 gives s × W, s from 1 to 2 gives (2 − s) ×
  W + (s − 1) × R, and above 2 gives (s − 1) × R. Fast walk is 1 +
  `fFastWalkInterpolationBetweenWalkAndRun` and jog 1 + `fJogInterpolationBetweenWalkAndRun`.
  `Skyrim.esm` sets them to 0.15 and 0.65, so fast walk is 1.15 and jog 1.65. Example: a horse
  with walk 125.11 and run 450 at fast walk moves 0.85 × 125.11 + 0.15 × 450 = 173.84 units a
  second.
- The game changes an actor's speed toward its goal at a bounded rate: each frame by at most dt
  times the acceleration, or dt times the deceleration when it slows. The race's acceleration and
  deceleration rates (`RACE` `DATA`) divide these; a rate whose size is at most 0.0001 counts as
  1. Combat doubles both.
  Nord and horse races have rate 1. [WARNING] The base rate in units per second squared was not
  found, so an OpenSky NPC reaches its new speed at once.
- Turning to face a point stops within the race's angular tolerance (degrees). With a bow,
  staff, or crossbow, `fAIUseWeaponToleranceDegrees` (10) is used instead. In combat the
  turn accelerates at `(1 / angular acceleration rate) * fCombatPathingRotationAccelerationMult`
  (2.0), and turns at `fCombatPathingNormalizedRotationSpeed` (2.25).
- A race with `DATA` flag `0x200` is immobile: AI movement never starts for it, and movement
  and teleport code treat it as unable to move.
- While an actor flies, path requests use the race's flight radius times its scale.
- A waypoint counts as reached within 12 units.
- At a door, the mover reaches the door point, reports the door, and moves its capsule to the
  paired door.
- At a ledge crossing, the mover leaves its walk controller and follows an arc to the landing
  point. The arc peaks 32 units above the higher end. It takes the horizontal distance over the
  run speed, between 0.35 and 1.2 seconds. The controller starts again at the landing.
- In water, the mover swims by the player's rule
  ([ground and water contact](ground-and-water-contact.md#water)), with float level 1.6.
  It walks out where the ground rises under it. A swimmer uses the swim gait and the swim speed,
  and reaches a waypoint on the bed below it.
- Other actors' bodies are solid to a walker: the player and every actor, each an upright capsule
  of its radius, or a walking long body's end spheres and body capsule. A walker plans round the
  standing actors ahead and fails its path when bodies hold it ([blocked walks](#blocked-walks)).
  A rider, the player included, is no body: it takes up its vehicle's space. A horse that tows a
  cart does not meet the actors on or pulling the same carts
  ([opening cart ride](opening-cart-ride.md#tullius-at-the-gate)). A marker another actor stands
  on counts as reached, or both would wait for it. This rule is OpenSky's own.

Progress is the distance to the next waypoint. Getting at least one unit closer resets the stuck
timer. After two seconds with no progress, the mover searches again once, from where it is to the
original target. A second stall, or a failed search, gives up. There is no loop of retries.

## Blocked walks

The game checks a walker that cannot go on in three ways. None of them ends the package.

- Steering. Each frame the walker checks whether its wanted direction hits something within
  1 s, and at least 0.25 s ahead. If it does, it tries a few other headings and may slow to half
  speed. It takes a clear heading, and its blocked time goes back to 0. With no clear heading it
  keeps pushing in its wanted direction, and the frame time adds to its blocked time.
- Other actors. While `bUseActorAvoidance` is on, the walker watches the nearest actors, at
  most `iMaxActorsToAvoid` (10). It watches an actor whose centre lies within its speed times
  `fAvoidanceTimeDelta` (3 s), kept between `fMinAvoidanceRadius` (256) and
  `fMaxAvoidanceRadius` (512), plus half its own radius, plus that actor's radius. An actor
  slower than 5 units a second counts as standing. A standing actor is looked at again when it
  starts or stops moving, and a moving one after `fMaxTimeSizeAvoidNode` (1 s) of watching. It
  gets an avoid zone of its radius plus `fAvoidNodeRadiusAdd` (11), cost `fAvoidNodeCost`
  (24), only when it lies ahead of the walker along the current path: a later path segment, or
  further along the same one. While the walker is blocked, an actor faster than 5 units a second
  gets no zone. Then the path is planned again round all the zones. Each zone is a sphere at the
  actor's place at that moment. It belongs to the new path request and does not move. A walker
  blocked for over `fMaxTimeBlockedByActors` (1 s) fails its path, the same failure as the stuck
  check but with no avoid zone. This check runs only while more than half the walker's radius of
  path remains.
- Stuck check. Over a window of at least 1 s the game compares where the walker wanted to go
  with where it went. Less than 10% of the wanted move counts as stuck. When the wanted move
  was small, at most 0.66 times the walker's radius, path following only starts again.
  Otherwise the path fails, and an avoid zone goes just ahead of the walker, so the next path
  goes round that spot. The zone's centre is one walker radius ahead in the wanted direction,
  its radius is the walker's radius, and its cost is `fDefaultAvoidNodeCost` (32). The new path
  request also gets `fDefaultStaticAvoidNodeRadius` (32). A cart is not an actor, so a horse
  on a navmesh path behind a cart meets this check.

No check and no failure count runs for a Patrol with static pathing. It even ignores its
off-path report at 5 walker radii ([static-pathing patrols](static-pathing-patrols.md)).

None of the three runs within about half the walker's radius of the path's end. A search that
finds no route also fails the path, unless its partial path is used ([search](#search)). A walk
has no overall time limit. Repeated failures at one spot lead to the fallback in
[a walk whose path fails](#a-walk-whose-path-fails).

A navmesh Patrol procedure does not fail when its path fails. On a later update it asks for a new walk
to the same point. It does not skip the point and does not turn back, so a blocked horse stands
and pushes against what blocks it. A point is reached when the path completes, or when the
walker is within the patrol radius plus 50 units across and about 180 units up or down. A
walker blocked just short of a point therefore goes on. A patrol fails only when its start
reference, its point list, or its current point cannot be found. A running or resumed patrol
keeps its points and its place along them. A new package starts at the start point, or at the
nearest point when Start At Nearest is set. Riders and towed carts have no rules of their own.

Example: in the Helgen opening the second cart's horse reaches the first cart, which waits at
the gate. Its patrol has static pathing, so it makes no avoid zone and plans no path: it stands
behind the cart and pushes until the way is free.

OpenSky builds the avoid zones round standing actors, the 1 s limit for a walker held by bodies, and
the zone just ahead of a stuck walker. It differs in three ways. Only an actor slower than 5 units a
second gets a zone, and a new path is planned only when a new one comes into view. An actor that
walks but has no mover, such as a fighter, counts as standing. The stuck check is OpenSky's own: two
seconds without progress, one new search, then the walk gives up. A walker held by bodies gets the
same one new search. A Patrol then walks to the same point again on the next update. Other
procedures fail as [package schedules](package-schedules.md#in-a-session) describes.

## A walk whose path fails

The game counts path failures per actor. A path that works sets the count to 0. A failure
more than `fMinFailureDistance` (50) units from the last one starts the count again at 1, so
only failures at about the same spot add up.

At `iWarpMaxPathFailureCount` (3) failures the game asks for two fallback paths to the goal, one of
them for a very thin actor of radius 5. It takes a point on the path that works, 100 units back
along it. The actor is moved to that point as soon as the point is off screen, or after 5 seconds.

A patrol walks to the same point again ([blocked walks](#blocked-walks)). A static-pathing
patrol never counts a failure ([static-pathing patrols](static-pathing-patrols.md)). The
Activate procedure plans the path again on later updates, with no time-out
([activate procedure](activate-procedure.md#a-blocked-path)). Whether a travel package ends
after a failure was not found.

## Position and triggers

While an actor walks, drawing, melee targeting, and combat read the mover's position. The saved
transform is written only at four moments: arrival, giving up, entering a new navmesh cell, and
just before a save. The cell builder applies saved transforms to actors too, so a rebuilt actor
starts where it was. No fixed step writes it.

A walk or a turn starts where the actor is drawn. That is the mover's own pose when it has one.
After a load the movement runtime is empty, so it is the saved transform, and only then the
placed `ACHR`.

The published heading follows the placement rule: `angleZ` turns clockwise from north
([player camera](player-camera.md)). A walk direction is an angle counter-clockwise from
+X, so the heading is a quarter turn minus the walk angle. An actor that walks east is drawn
facing east.

### Standing height

An `ACHR` height can sit inside the road or floor mesh the actor stands on. In Helgen, the
prisoners are placed up to a knee deep in the cobbled road. The game's character controller
pushes an actor out of the floor. The cell build does the same: it lifts an actor onto the
highest walkable static surface above its feet, up to half the actor capsule. A floor higher than
that is a roof or a bridge over the actor, so the actor stays where it is. An actor is never
moved down.

Each moving actor checks which trigger volumes it is in once per frame. The trigger event carries
the actor when it is not the player, so scripts get that actor as `akActionRef`. When a move ends,
the actor leaves any volumes it is still in.

## Animation and the cap

Movement and animation meet in one value: actor, direction, gait, yaw, and frame time. It has no
writable transform, so a later combat or package system can use it without becoming a second owner
of movement. The app plays `mt_walkforward.hkx` or `mt_runforward.hkx` for the actor's gender. The
clips play in place while the capsule moves the actor. Combat clips still interrupt and return
([actor animation](actor-animation.md)).

Movers are capped at eight, with a 2 ms CPU budget for all of them in a 16.67 ms frame. Why NPCs
use in-place clips instead of full behavior graphs was measured, not guessed: eight vanilla
behavior graphs cost more than the whole 2 ms budget even in an optimized build, before
collision, paths, triggers, or drawing. The clip drive uses a small part of the budget.
`make test PLAN=Perf` measures both ([testing](../testing.md)).

## Debug overlay

The navigation overlay reads the same graph as the search. It fills triangles with one colour per
cell, highlights the latest current corridor, and draws its waypoint line. Both toggles are off by
default. `openskycli render --navmesh-overlay` captures it ([CLI](../tools/cli.md)).

## What the game does the same way

The game also jumps only at ledge links: it has no jump over a gap or an obstacle the navmesh
does not link. Its jump uses `fLedgeJumpHeightBuffer` (16). A swim also follows the navmesh,
which covers water surfaces with water triangles, so an NPC crosses open water only where that
navmesh exists. The game splits a path at each ledge down and at each land and water crossing,
as OpenSky does.

## Swimming after the player

The game has a store per follower for the player's swim path, so a follower with no water navmesh
can swim after the player. How the game fills and uses it was not traced. OpenSky keeps one trail:
while the player swims, it drops a point every 128 units and keeps the last 64. When a move finds
no navmesh path, and its target is within 512 units of the newest point, the actor joins the trail
at its nearest point, within 1,024 units, and swims along it to the target.
Leaving the water keeps the trail, so a follower left on the far bank still crosses.
