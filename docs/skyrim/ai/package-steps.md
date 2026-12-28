---
type: Game Behaviour
title: Package steps
description: How the procedure tree of an AI package runs, what follows a step that fails, what the
  last step does after its success, and when a package ends.
tags: [ai, actors, packages, procedures]
---

# Package steps

## Procedure tree

A template's branches form a tree ([packages](../formats/packages.md#procedure-tree)). The branch
rules come from the Creation Kit wiki page <https://ck.uesp.net/wiki/Category:Package_Templates>:

- Sequence runs its children in order. After its last child it reports success.
- Stacked runs the first child whose conditions are true.
- Random runs one child with true conditions, picked at random.
- Simultaneous runs its children in list order at each update. It ends when a child is finished, and
  a failed child counts as finished. In that update the children after it do not run. With flag 2 in
  `PRCB` all children run, and it ends when all of them are finished in the same update.
  `SitTarget`, `Sit`, and `Eat` use that flag. The branch never reports a failure.
  - Every 3 s the conditions of the children are tested again. A child that turned false drops out,
    and a child that turned true joins with a new state.
  - When a child changes the actor's package, the other children do not run in that update.
- A Sequence, Stacked, or Random whose `PRCB` repeat flag is set starts again when it succeeds, and
  reports no success. A repeating Random shuffles its children again once all of them were used. No
  repeat was seen for Simultaneous.
- A procedure with `FNAM` set ends the whole package when it succeeds.
- Each step of a Sequence, and each repeat, starts fresh and reads its inputs again.
- The next step of a Sequence, and the next repeat, starts in the next update. Only a Find that
  succeeds lets the tree go on in the same update, with up to 20 passes. There is no other wait.

## A step that fails

A failed step is finished, like a step that succeeded, but it never ends the package. This holds at
every process level, in and outside scenes.

- After a failed step of a Sequence the next step with true conditions starts in the next update.
  The failed step is not tried again, also not after the actor's cell loads or after a
  [save](#a-save).
- The last step of a tree keeps its state and runs again at each update, after a success and after a
  failure. There is no wait and no limit. Only the repeat flag takes a Sequence back to its first
  step. What the step then does depends on its [kind](#a-repeat-of-the-last-step).
- A Sequence or a Stacked fails itself only when no child has true conditions. It starts at its
  first child again in the next update.
- A refused cast is no failure. At the High level UseMagic asks again at each update, and the number
  of casts left stays. Without a target, a spell, or a place the step fails.

Example: in Sequence[UseMagic, Travel] with an empty target alias the actor starts to walk one
update later and never casts. A package with only that UseMagic casts as soon as the alias is
filled.

### A last branch that is Simultaneous

A Simultaneous at the end of the tree, or as the last child of a Sequence without a repeat flag,
runs again as a whole in the next update. Its children keep their state: nothing starts again, and a
finished child is not skipped. The rules for one update stay the same. So with flag 0 the children
before the first finished child go on, and those after it do not run.

## A repeat of the last step

A repeat is one more update of the same state. A kind with a count or a "done" mark does nothing
more. A kind that tests a place or a condition tests it again. With a repeat flag on the parent the
state is new, so the counts are full again.

| Kind | A repeat after a success |
| --- | --- |
| Travel | [Outside its place](#outside-the-place) the actor walks back. Inside it does not walk, but a standing actor turns to the heading of the place again. A rider, a cart passenger, and a mount do not turn. The place moves with its reference |
| Sit, Sleep | Out of the seat or bed the actor walks there and enters again. In it nothing happens |
| Follow, with an end area | Follows again once the actor or the target is outside the area. This row is only partly read |
| Escort | Walks back from outside the goal, at most once a second. An escorted actor that is away makes the escort go on |
| Patrol, not repeatable | Stays at the last marker. A push alone does not bring it back |
| Activate | An object or furniture: nothing. An actor: activated again at each update, and walked to when it is out of reach |
| Find | Empties its list and searches again. When it finds nothing now, it looks again after 3 to 5 s |
| UseWeapon | No new attack. Outside its place the actor walks back like a Travel. The weapon stays out |
| Flee | A new threat inside the distance makes it flee again |
| UseIdleMarker | Goes on with the idles of the marker. An actor whose walk was replaced walks there again |
| Wait | Counts its time again, so one success for each wait time |
| Acquire, UseMagic, Shout, Say, ForceGreet, LockDoors, UnlockDoors | Nothing more, and no walk back |

Eat, Wander, Sandbox, Guard, HoldPosition, a plain Follow, and a repeatable Patrol with two or more
markers never succeed.

### Outside the place

The test of a place uses the actor's own position. A rider's position is its [saddle
bone](../world/riding.md), about 121 units above the ground, and the [height
limit](package-schedules.md#travel-arrival) of a small place is 100. So a rider at a marker on the
ground counts as outside. No test puts the mount's position in its place.

A Travel at the High level that finds its actor outside looks at its last path first:

- The path is finished, and no other move came after it: the step succeeds again, with no walk.
- The path was dropped or replaced: the step asks for a new path. The first update that finds the
  actor inside drops the finished path, so an actor that something pushes out later walks back.

So a rider arrives once and then stands still. It also does not follow its marker when that moves.
At the Middle-high level each success drops the path, so the step asks for a new path at each
update. The mount already stands at the goal, so nobody sees it move.

An Escort at the High level succeeds only through the test of its goal. The end of its path does not
count. A rider above the height limit never ends it, and asks for a walk again after 1 s.

At Middle-low and Low a rider has the position of its mount, so it passes the test.

At Middle-low and Low, Travel tests its place in the same way and walks with the cheap walk. Find
gets only the actor's own items. Flee walks again from outside its goal area. A Patrol does nothing
more. Sit, Sleep, and UseIdleMarker only walk and never succeed.

## When a package ends

Only the success of a step with `FNAM` ends a package. The end of the tree does not, and a branch
never does, whatever its flags. So a tree that reaches its end without such a success leaves its
package running. The repeat flag has no part in this.

- The end fragment and `OnPackageEnd` run together at the first success of a step with `FNAM`, and
  at most once in one run of the package. Later successes send nothing. A new run starts when the
  actor changes package, or when its package is restarted.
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

## A save

A save keeps the running package at every process level, and a load puts it back. The package is not
entered again, and no step starts anew. The save has:

- the present child of each Sequence and Stacked, the present child and the shuffled order of each
  Random, and the state of every child of a Simultaneous;
- the state of each running step, its timer, and its path;
- the inputs that differ from the package record, such as a filled object list;
- the timers and hours of the package, the last update hour, and the gait.

Most steps lose nothing. These are the exceptions:

| Case | After the load |
| --- | --- |
| The package record changed, so the saved tree does not fit | The package starts at its first step |
| The package no longer exists | The actor picks a package |
| UseWeapon | The present attack [starts from its beginning](use-weapon-procedure.md#the-end) |
| Patrol | Markers that no longer exist leave the list, and the present index stays inside it |
| Sit and Sleep | When the target can no longer be found, the walk to it is made again from the input |
| Sandbox | An entry that is gone leads to a [new pick](sandbox.md#weights) |
