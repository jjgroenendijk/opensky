---
type: Subsystem
title: Sandbox procedure
description: Which sandbox parameters and settings OpenSky reads.
tags: [engine, ai]
---

# Sandbox procedure

The game's sandbox rules are on [the Skyrim page](../../skyrim/ai/sandbox.md).

## Parameters

OpenSky reads Allow Eating
(position 1), Allow Sleeping (2), Allow Conversation (3), Allow Idle Markers (4), Allow
Sitting (5), Allow Wandering (6), Energy (8), and Allow Special Furniture (9). A missing Allow
Conversation or Allow Wandering counts as on. A missing Allow Special Furniture takes the value of
Allow Sitting. A missing Energy takes the Energy of the actor's record
(`ActorValueBaseline.general`), read once when the procedure starts.

## Talking

An actor that runs a sandbox looks for a partner inside its sandbox place, and not inside the social
radius. The partner must be at most the package radius from the centre, both flat and in height. A
radius below 100 counts as 100. The flat limit of a small place depends on its centre: at least 150
for furniture and at least 50 for a plain marker.

## Eating

`eatSitting` ends when `GetSitting` reads 3 for the actor. The coordinator then sends `seated`, and
the machine starts `eatStanding` on the same seat with a new time. `IdleCoordinator.eat` picks one
entry of `IdleStore.foods`, which comes from the default object `EPDF`. It runs the `ActionIdle`
tree with that food as the target and as the used item that `GetIsUsedItemType` reads.

The answer is a `SandboxMealIdle`:

| Answer | What the machine does |
| --- | --- |
| `noFood` | It leaves its seat and picks again at once. |
| `waits` | It returns `eat` again at each tick. `IdleCoordinator.meals` keeps the food meanwhile. |
| `plays` | It gets `eats` and stops asking. |

An Eat procedure uses the same idle with its own food (`PackageProcedure+Eat.swift`). A food input
that names a form goes to `IdleStore.foods(of:)`, which gives one entry of a form list. With Create
Fake Food off, the machine first returns `takeFood`. `AIPackageFoodAdapter` then finds the first
matching item, uses it up twice, and sends the equip events once. After that the machine eats the
item it took. The machine asks at each tick, and `IdleCoordinator.fedActors` keeps an idle that
played from starting again. `stopEating` removes the actor from that set, so its next ask starts the
idle again.

After `noFood`, `failedMeals` gives that entry no weight until the next list.

`IdleCoordinator` stops the idle of a standing eater that starts to move. `stopStandingMeals` stops
it when the player waits or rests.

## The choice

`PackageProcedureMachine` is pure, so it cannot look for chairs itself. It works in steps:

1. The machine returns `seekActivities` with its area and the kinds it allows.
2. `FurnitureCoordinator.sandboxOffers` answers with the free seats, and
   `IdleCoordinator.sandboxMarkers` with the free idle markers whose conditions pass.
3. The machine turns the offers into candidates and picks one by weight. `SandboxWeights` holds
   the counter of each kind.
4. For a seat, it asks for a reservation with `reserveSeat`. When another actor took the seat in
   the meantime, the actor wanders. For a marker, `IdleSearchArea.wanted` tells the idle runtime
   which one to claim.

The machine asks for the offers at each pick. It keeps the offers of the pick that built the list,
with a random life of 3 to 6 real seconds. A pick inside that life takes only the offers that are on
the old list, still free, and still inside the area, and takes the present place of each. For that
question `SandboxSeatRequest.isRetest` is true: the distance counts in 3D, without the height limit.
A taken seat and a new centre end the life early. So does `placedByGame`, which the coordinator
sends to a sandboxing actor that a wait or a rest put somewhere else.

The time of an activity on a seat or a bed starts at the event `seated` (`clockRuns`).

`SandboxProgress.wander` lasts over all the walks of one Wandering activity. It holds the activity's
length and the seconds the actor still stands. `clock` brings the actor's position, from which the
next wander point is taken. After a walk back to the centre, `arriveBackAtCentre` goes on with
`wander` when there is one, and asks for offers otherwise.

A meal or a night has a start time. `servedSlot` holds the start of the last one that made the
actor choose, so each slot cuts only one activity. A sleeper whose time runs out at night gets a new
duration and stays in bed.

## The centre

The centre follows its reference while the sandbox runs. At each `clock` event an actor that stands
or sits is tested against its place, and at its seat too when it uses one. Outside it:

- An actor on a seat, a bed, or an idle marker gets up. The machine waits in `leavingPlace` and
  keeps the activity in `SandboxProgress.goesBack`. The world answers with `SandboxPlaceHold`. With
  `held` the actor reserves the same place again and walks there, and the activity gets a new clock
  of the same length. With `lost` it picks from a new list.
- Any other actor picks again. When it picks wandering, it walks to the centre first.
- After a walk that failed, the test waits until the next pick.

`FurnitureCoordinator.keptSeats` keeps the seat of every NPC that got up for 5 s after its exit
clip. `IdleMarkerClaims` does the same for a marker, from the moment the actor leaves it.

The machine sends `seekNextPlace` when it starts and at each new centre. The world answers with the
next reference of the chain, read from the plugins, so a chain can leave the loaded cells. The first
answer also gives the idle time. `moveAlongChain` runs at each activity end after that time.

## Settings

OpenSky uses the defaults from the Creation Kit wiki table, and a plugin that adds one overrides it.

OpenSky reads only the `fSandbox...` names. A night starts between `fSandboxSleepStartMin` (19)
and `fSandboxSleepStartMax` (1, on the next day).

## Game hours

That the durations are game hours is an inference: the wiki gives hours only for meals and
sleep. With game hours, a sandboxing actor stays at a marker for about a minute of real
time, as in the game.
