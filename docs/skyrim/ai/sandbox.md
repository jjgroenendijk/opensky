---
type: Game Behaviour
title: Sandbox procedure
description: How a sandboxing actor picks and times its activities and meals from the game settings.
tags: [engine, ai]
---

# Sandbox procedure

A sandbox procedure does one activity after another inside its package's place
([package schedules](package-schedules.md)). Source: the Creation Kit wiki page
<https://ck.uesp.net/wiki/Sandbox_(Procedure)>, and the game settings, read from the install.
All times are in game hours.

Each activity lasts `fSandboxDurationBase` (0.2) times the multiplier of its kind, scaled by
the procedure's Energy input (0 to 100):

```text
base     = fSandboxDurationBase * fSandboxDurationMult<Kind>
energy   = base * (1 + Energy * fSandboxEnergyMult * fSandboxEnergyMult<Kind>)
duration = random between energy * (1 - fSandboxDurationRangeMult)
                      and energy * (1 + fSandboxDurationRangeMult)
```

The kinds are Furniture, IdleMarker, EatSitting, EatStanding, Sitting, Sleeping, and
Wandering. Example: an idle marker with Energy 50 lasts 0.2 x 1.5 x (1 + 50 x 0.05 x -0.05)
= 0.26 game hours, about 47 real seconds at timescale 20.

- An actor [inside the place](#a-centre-that-moves) starts at once. An actor outside walks in first.
- After a walk to a random point, the actor stands for a Wandering activity. When the idle
  runtime gave it an idle marker, it uses the marker for an IdleMarker activity instead. A
  marker that the idle runtime gives during a Wandering activity ends it and starts an
  IdleMarker activity.
- A walk to the area that fails is asked for again after a blocked wait. When the walk to an activity
  fails, the actor picks another activity ([failed
  walks](package-schedules.md#a-walk-whose-path-fails)). The wiki says the procedure never completes,
  so a point the actor cannot reach does not end it.
- When an activity ends, the actor leaves its marker and walks to a new random point. The
  idle runtime does not give it the same marker, or one closer than
  `fSandBoxInterMarkerMinDist` to it, until it has done one Wandering activity.
- When the Allow Eating input is true, the actor eats three meals a day. Each meal starts at a
  random time between `fSandboxBreakfastMin` and `fSandboxBreakfastMax` (then Lunch, then
  Dinner), and lasts between `fSandboxMealDurationMin` and `fSandboxMealDurationMax`. The
  times are rolled once per game day. A meal that starts cuts the current activity short.
  Inside a meal with a free seat found, the actor almost always eats on a seat
  ([eating](#eating)).
- The centre can move along a chain of references ([a centre that
  moves](#a-centre-that-moves)).
- When the Allow Idle Markers input is false, the idle runtime gives the actor no marker.
- Each pick uses the whole list of [candidates](#candidates), and is random by weight. Allow
  Sitting (default true) admits sit and lean markers, Allow Sleeping admits beds, and Allow
  Special Furniture admits crafting stations. Furniture flagged Ignored By Sandbox and furniture
  owned by someone else are skipped. The actor walks to the seat and sits for a Sitting,
  Sleeping, or Furniture activity, then stands and walks on. Only the seat just used is left
  out, so the actor can go from one seat to another.

## Wandering

During one Wandering activity the actor walks more than once. After each walk it waits a random time
from 0 to (100 - Energy) / 2 real seconds, and then walks to a new random point. This Energy is the
one of the NPC record, not the package's input. With Energy 50 the wait is 0 to 25 s. The direction
of a walk is within 45 degrees of the way back to the centre. Its distance is random, up to the
radius.

## A centre that moves

The centre follows its reference. The actor is inside the place when its own position is inside, or
when the furniture it uses is inside. A position is inside when all of these are true:

- its flat distance to the centre is within the radius, with nothing added;
- its height differs by no more than the radius, or 100 units when the radius is smaller;
- its height is between `fSandboxCylinderBottom` and `fSandboxCylinderTop`.

The game tests this only while no path of the actor runs. `fSandBoxRadiusHysteresis` (50) has
another use: a running path is replaced when its goal is further from the centre than the radius
plus 50, in 3D. A walk to the centre ends within the area radius, but at least 35 units.

At the High [level](ai-process-levels.md), an actor on a seat, a bed, or an idle marker that finds
itself outside does this:

```mermaid
flowchart TD
    A[Outside, and no path runs] --> B[Asks for a path to the centre]
    B --> C[Stands up, or leaves the marker]
    C --> D[Old activity runs again: new clock, same length,<br/>and a path back to the same place]
    D --> E{Place still held or reserved?}
    E -- no --> F[Picks a new activity from a new list]
    E -- yes, place within radius + 50 --> G[Goes back and uses it]
    G --> A
    E -- yes, place further out --> H[The two paths replace each other]
    H --> E
```

- The actor does not first arrive at the centre. The path back starts in the update in which it
  stands. The clock starts again at each update until the actor has the place.
- After it gets up, the place stays reserved for 5 real seconds, not counted while the game is
  paused. They start when the exit clip ends. A walk to a seat and the use of it hold the seat
  without a limit. The player has no such reservation.
- When the reservation ends, or another actor takes the place, the actor picks at once. The game has
  forgotten the old place by then. So it is left out only when it is outside the radius, like any
  other candidate, and it can be picked again when the centre has moved back.
- How far the actor moves while the two paths replace each other is not known.
- An actor that sits and eats is not told to stand. It goes on eating.
- An actor that wanders, or that has no activity, makes a new pick on the next update. It does not
  finish the walk first. When it picks wandering again, the walk to the centre goes on until it is
  inside. Any other activity drops that walk.
- When the centre moved along its chain, the actor picks from a new list at once.

That the sandbox keeps its state while the actor gets up is most likely, not certain.

An actor below the High level walks back only when it is outside the place. When its cell is not
loaded, it is put on the centre at once. In a loaded cell it walks, also when that cell is not
attached.

The centre can also go along a chain. The first centre needs a link without a keyword to another
reference, and a patrol idle time (`XPRD`). The sandbox reads that time once, at its start, and
counts it in real seconds of unpaused play. After that time the centre moves one link each time an
activity ends. The `XPRD` values of later references are not read. The chain stops at a link that
points to nothing or to itself. Example: the first centre has an `XPRD` of 30 and links to a second
and a third. An activity that ends at 40 s moves the centre to the second. The next end moves it to
the third.

## Candidates

The game builds the list of possible activities only when it picks one. Each list gets a random life
of 3 to 6 s: a pick inside that time uses it again, and a later pick builds a new one first. Every
pick tests each entry again with the present place of its object. An entry in another cell or
worldspace than the centre, further than the radius in 3D, or without a free place gets no weight
for this pick. It can come back at a later pick. The height limit is not tested again. A seat in use
is not dropped because it moved, unless the actor is then outside the place.

The life ends early when Allow Eating or Allow Sleeping is switched off during that activity, when
another actor takes the seat, and when the centre moves on along its link chain. A new pick is also
forced, with a new list, when the game places the actor during a wait, or as its cell loads. The
second one needs an actor with no activity, or with one that has no object. The placement uses a
random point on the navmesh, for a seat or a bed too. The actor then gets on that seat only through
the [instant entry](../world/furniture-instant-entry.md). An idle marker puts the actor on the
marker only at the [start placement](../actors/unloaded-actors.md) of a game.

Example: a list is built at 0 s with a life of 4 s. The walk to its chair fails at 2 s, and the next
pick uses the same list without that chair. A pick at 5 s builds a new one. These times are built
into the program, as are the 6,000 and 100 units below.

- It takes furniture and idle markers inside the package radius. A radius of 0 searches 6,000
  units.
- The height is from 100 units below the centre (`fSandboxCylinderBottom`) to 150 above it.
- The reference must be enabled, usable by the actor, allowed by ownership, and in the same cell
  or worldspace. It must have a free place.

| Kind | How many candidates | Needs |
| --- | --- | --- |
| Sitting | One for each seat | Allow Sitting |
| Eat sitting | One for each seat, beside the one above | Allow Eating |
| Sleeping | One for each bed | Allow Sleeping |
| Special furniture | One for each reference | Allow Special Furniture; without that input, Allow Sitting |
| Idle marker | One for each marker whose conditions pass | Allow Idle Markers |
| Eat standing | One in total | Allow Eating |
| Wandering | One in total | Allow Wandering |

When an activity ends by its clock, its meal, or its sleep time, the chair just used is left out,
except to change between sitting and eating on it. The idle marker just used is left out. After an
idle marker, another marker nearer than 100 units is left out too.

## Weights

The pick is random by weight. Distance has no weight.

- The weight is a counter for the kind. All counters start at 128. Each pick raises every counter
  by 1, up to 255. The kind that was picked then drops to 1.
- Each candidate has the full weight of its kind. So ten chairs count ten times.
- In a meal time with a seat found, eat sitting weighs 100,000, eat standing 100, and every
  other kind 1.
- In a sleep time with a bed found, sleeping weighs 100,000 and every other kind 1.
- A meal or sleep time that starts cuts the current activity short.
- A seat whose entry [hangs or is refused](../world/furniture.md#stuck-on-the-way-on-or-off) keeps
  its weight and its activity: the actor tries the same seat again.
- An object that the actor finds no path to gets a weight of 0, with all its uses: a chair can be
  in the list for sitting and for eating. This holds for this actor only. It lasts until the list is
  built again, and the pick that follows at once leaves the object out too. An object whose activity
  ended by itself gets the 0 as well.

A save keeps the list, the weights, the activity, and the timers. After a load, entries whose object
is gone leave the list. If one did, or the furniture of the activity is gone, the actor picks again.
It reserves its seat again. If another actor has that seat, it takes another free place on the same
furniture, and picks again when there is none.

Example: a chair stands behind a closed-off navmesh. The actor fails to reach it, picks something
else at once, and tries the chair again from a later list.

## Duration values

These are the values in the masters. The base is 0.2, `fSandboxEnergyMult` is 0.05, and
`fSandboxDurationRangeMult` is 0.25. When the procedure has no Energy input, the Energy of the NPC
record's AI data is used: a whole number from 0 to 100, read once when the procedure starts. It is
not an actor value. An input of 0 still counts as an input, and the vanilla `Sandbox` template
always has one.

The duration is rolled when the activity starts. Its clock starts when the actor sits (`GetSitting`
is 3) or lies in the bed (`GetSleeping` is 3), at once for eating while standing, and on arrival for
an idle marker.

| Kind | Multiplier | Change per energy |
| --- | --- | --- |
| Sitting | 2 | -0.1 |
| Sleeping | 2 | -0.1 |
| Special furniture | 3 | -0.1 |
| Idle marker | 1.5 | -0.05 |
| Eat sitting, eat standing | 1.5 | -0.05 |
| Wandering | 0.5 | 0.2 |

## Eating

Eat sitting is only the walk to the seat and the sitting down. Once the actor sits, the activity
changes to eating on that seat, with a new duration. So eat standing means "eat where you are".

The food is one random entry of the default object "Eat Package Default Food", each with the same
chance. In `Skyrim.esm` that is the list `EatPackageDefaultFood`: a sweetroll, a tomato, a carrot,
two apples, and two breads. The food must be a potion, a food, or an ingredient. The actor's
inventory is not used and does not change. Without such an item the activity fails: its entry gets
no weight, and another activity is picked in the same update.

The actor then performs `ActionIdle` with the food as the target, and the idle tree picks the clip.
`EatingRoot` needs a food item (`GetIsUsedItemType`) and a `GetRandomPercent` below 50. Its next
sibling `DrinkingRoot` needs only the food item. So half of the picks eat and half drink. When no
idle plays, the actor asks again at each update until one plays, and only then it counts as eating.
The idle of a standing eater stops when the actor starts to move, when the player waits or rests,
and when the activity ends.

The [Eat procedure](#the-eat-procedure) asks for the same idles.

| Actor | Eats: idle, event | Drinks: idle, event |
| --- | --- | --- |
| Sits (`GetSitting` is 3) | `ChairEating`, `ChairEatingStart` | `ChairDrinkingStart`, same event |
| Sits on the Dawnguard vampire chair | `VampireChairEating`, `ChairVampireEatingStart` | `VampireChairDrinking`, `ChairVampireEatingStart` |
| Stands | `idleEatingStandingStart`, same event | `IdleDrinkingStandingStart`, `idleDrinkingStandingStart` |

`ChairEatingSoupStart` has no parent in the tree, so this never picks it.

## The Eat procedure

The Eat procedure also makes an actor eat where it is. Its input Create Fake Food decides where the
food comes from. A missing input counts as true. All vanilla packages on the `Eat` template have
true.

| | Create Fake Food true | Create Fake Food false |
| --- | --- | --- |
| Food input is a type | One random entry of "Eat Package Default Food" | The first matching item in the actor's inventory |
| Food input is a form | That form; a form list gives one random entry | The same, for that form |
| The food must be | A potion, a food, or an ingredient | In the inventory |
| Inventory | Does not change | Loses two pieces, or one when the actor has only one |
| Magic effects | None | Given for each piece |
| Script events | None | `OnObjectEquipped` can fire for the first piece |

With false, the item is taken once, at the first update at which the actor can eat. The actor must
sit, or stand still, and the player must not sleep or wait. The game first uses the item the normal
way, and the procedure then does the eating step again for the same item. So two pieces go. The
script events for the loss of an item most likely come too. In the vanilla template a Find and an
Acquire step run first, so the actor normally has the item.

- When no idle plays, the actor asks again at each update. Once an idle plays, it asks no more, and
  the animation loops by itself.
- The idle of a standing eater stops when it starts to move, and when the player sleeps or waits.
  After that the actor asks again, and uses no new item.
- The procedure fails when it has no food input, no fitting food, or no item in the inventory.
- At the High and Middle-high [levels](ai-process-levels.md) it never succeeds. It runs until the
  package ends, and then the idle stops. At the lower levels it succeeds at once.

## Conversation

Allow Conversation is not an activity and changes nothing in the list. When it is true, the
running package may take part in talks with others, from the start of the procedure. Whom the actor
can talk to is on the [random conversations](../dialogue/random-conversations.md) page.

## Parameters

The wiki lists twelve parameters. The procedure in the vanilla `Sandbox` template (`PACK`
named `Sandbox` in `Skyrim.esm`) has ten, read from its `PKC2` indexes and `BNAM` names on
the install: Location, Allow Eating, Allow Sleeping, Allow Conversation, Allow Idle Markers,
Allow Sitting, Allow Wandering, Prefered Path Only?, Energy (default 50), and Allow Special
Furniture. There is no Allow Furniture or Min Wander Distance.

`Skyrim.esm` holds only 14 of the settings: the duration base, the cylinder bottom, the
radius hysteresis, the lunch, dinner, and meal-length bounds, and the duration multipliers
and energy multiplier of furniture, idle markers, and eating. The others, such as
`fSandboxBreakfastMin`, `fSandboxDurationRangeMult`, and `fSandboxEnergyMult`, live only in
the game's executable. The Creation Kit wiki lists their defaults in the table
<https://ck.uesp.net/wiki/Category:Settings>.

The wiki's procedure page also lists meal and sleep times as `iSandbox...` settings, such as
`iSandboxLunchMin` (11) and `iSandboxLunchMax` (14), each with its own page
(<https://ck.uesp.net/wiki/ISandboxLunchMin>). `Skyrim.esm` holds no setting with these
names, and the settings table has the `fSandbox...` names with other values (lunch 11.5 to
12.5).
