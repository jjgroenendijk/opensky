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

- An actor inside the place starts at once. Inside means within the radius plus
  `fSandBoxRadiusHysteresis`, and between `fSandboxCylinderBottom` below and
  `fSandboxCylinderTop` above the centre. An actor outside walks in first.
- After a walk, the actor stands for a Wandering activity. When the idle runtime gave it an
  idle marker, it uses the marker for an IdleMarker activity instead. A marker that the idle
  runtime gives during a Wandering activity ends it and starts an IdleMarker activity.
- A walk that fails starts a Wandering activity where the actor stands. The wiki says the
  procedure never completes, so a point the actor cannot reach does not end it.
- When an activity ends, the actor leaves its marker and walks to a new random point. The
  idle runtime does not give it the same marker, or one closer than
  `fSandBoxInterMarkerMinDist` to it, until it has done one Wandering activity.
- When the Allow Eating input is true, the actor eats three meals a day. Each meal starts at a
  random time between `fSandboxBreakfastMin` and `fSandboxBreakfastMax` (then Lunch, then
  Dinner), and lasts between `fSandboxMealDurationMin` and `fSandboxMealDurationMax`. The
  times are rolled once per game day. A meal that starts cuts the current activity short.
  Inside a meal, each activity is EatStanding, which asks for the eat loop.
- When the Allow Idle Markers input is false, the idle runtime gives the actor no marker.
- After an activity that did not use furniture, the actor looks for a free seat in the
  place: the nearest one that its inputs allow. Allow Sitting (default true) admits sit and
  lean markers, Allow Sleeping admits beds, and Allow Special Furniture admits crafting
  stations. Furniture flagged Ignored By Sandbox, furniture owned by someone else, and the
  furniture the actor used last are skipped. The actor walks to the seat and sits for a
  Sitting, Sleeping, or Furniture activity, then stands and walks on. With no seat, it walks
  to a random point. The wiki gives the object just used a chance of zero, so the actor
  never takes furniture twice in a row.

## Candidates

The game builds the list of possible activities at a random time every 3 to 6 s, or at once when
it must pick. These two times are built into the program, as are the 6,000 and 100 units below.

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

The chair just used is left out, except to change between sitting and eating on it. The idle
marker just used is left out. After an idle marker, another marker nearer than 100 units is left
out too.

## Weights

The pick is random by weight. Distance has no weight.

- The weight is a counter for the kind. All counters start at 128. Each pick raises every counter
  by 1, up to 255. The kind that was picked then drops to 1.
- Each candidate has the full weight of its kind. So ten chairs count ten times.
- In a meal time with a seat found, eat sitting weighs 100,000, eat standing 100, and every
  other kind 1.
- A meal or sleep time that starts cuts the current activity short.

## Duration values

These are the values in the masters. The base is 0.2, `fSandboxEnergyMult` is 0.05, and
`fSandboxDurationRangeMult` is 0.25. Without an Energy input, the actor's own Energy is used.

| Kind | Multiplier | Change per energy |
| --- | --- | --- |
| Sitting | 2 | -0.1 |
| Sleeping | 2 | -0.1 |
| Special furniture | 3 | -0.1 |
| Idle marker | 1.5 | -0.05 |
| Eat sitting, eat standing | 1.5 | -0.05 |
| Wandering | 0.5 | 0.2 |

## Conversation

Allow Conversation is not an activity and changes nothing in the list. When it is true, the
running package may take part in talks with others, from the start of the procedure. A talk
between two NPCs in a sandbox reaches the package radius plus 384 units.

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
