---
type: Game Behaviour
title: Activate procedure
description: "How the game runs an AI package Activate procedure: the reach, the activate action and its wait, how Number to Activate is counted, furniture targets, blocked paths, and the cheap version at low process levels."
tags: [engine, ai, packages]
---

# Activate procedure

An Activate procedure walks an actor to a target reference and activates it. Its inputs are the
target, "Number to Activate", and a destination. The opening's furniture packages use it: for
example `MQ101TorolfUseFurnitureStart` (`000D95F3`) runs the template `ActivateSpecialFurniture`
(`000A31E4`), a Sequence with one Activate procedure, with Number to Activate 1 and the
`RailLeanMarker` furniture `000D95F2` as its target.

## Reach

The target is in reach when both hold:

- the horizontal distance is at most 300 units plus the target's extra reach;
- the height difference is at most 200 units plus the extra reach.

The distance goes to the reference's own position. The size of its model and its scale do not
count. The program's 300 and 200 are in force, because no installed plugin sets them.

| Target | Extra reach |
| --- | --- |
| Ordinary object, furniture, or actor | 0 |
| A light | The radius of its `LIGH` record plus the reference's `XRDS`. The live light is not read |
| A placed projectile | The radius of its light record plus the reference's `XRDS` |
| The map marker static | Its `XRDS`, or 1000 when that is 0 or missing |
| Another object with `XRDS`, most likely when it is destroyed | Its `XRDS` |

Example: a light with record radius 256 and `XRDS` 50 has a reach of 606 and 506.

The walk to an ordinary target ends within 5° of facing it.

A furniture target is walked to with a radius of the larger of the reach and 150 units, and a
facing tolerance of 10°. `Skyrim.esm` sets both; without it they are 25 units and 1°. The actor
then walks to the furniture marker, with a radius of 50 units (25 without `Skyrim.esm`), and ends
facing the marker's heading. That radius is ten times larger while the actor flies: `GetFlyingState`
1, 2, 3, 4, or 6, but not 0 (on the ground) or 5 (perched).

When the target moves more than the smaller of 0.75 × reach and 300 units from the walk's goal,
the walk is planned again.

## At the target

```mermaid
stateDiagram-v2
    [*] --> Succeeded: count 0 or less at the start
    [*] --> Walking
    Walking --> Walking: path failed, plan again on a later update
    Walking --> Furniture: in reach, target is furniture
    Walking --> Animating: in reach, ordinary target
    Animating --> Activated: 1.0 s later
    Furniture --> Counted: actor is sitting, or sleeping in a bed
    Activated --> Counted
    Counted --> Walking: count left, next entry in the object list
    Counted --> Failed: count left, no next entry
    Counted --> Succeeded: count 0 or less
```

An ordinary target: the actor sends its activate action to its animation, waits 1.0 second of
frame time, then activates the target. The action's target is the target reference. When the
animation refuses the action, or no idle fits, the actor still waits and activates.

A target whose model carries an extra-data block named `INT` has an interaction point: a position
and a heading.

- The actor walks to that position, in the object's own axes, and turns to the object's heading plus
  the stored one. The heading is stored in thousandths of a radian. The actor must end within 1° of
  it.
- The action and the 1.0 s wait are left out. At the activation the actor is put exactly on the
  point and heading, and the actor and the object play the activate action as a pair.
- When the actor or the object refuses that action, the whole activation is refused.
- Record header flag `0x100000` on the target's base record switches off the exact place and the
  paired action. The walk to the point and the activation stay. The game tests the flag on any
  kind of base record. The player never uses the pairing.

No mesh of the game has such a block. None of the 22,761 `.nif` files in the installed archives, those
of the Creation Club included, holds the name `INT`. So only a mod can use an interaction point.

A furniture target: the actor uses the furniture. The procedure counts one and succeeds as soon as
the actor is sitting, or sleeping for a bed. It does not keep running while the actor uses the
furniture. The actor most likely gets up when another step or package needs it to.

An actor target gets no action and no wait. The walk to it ends within 5° of facing it. Then the
actor activates it on each update until that succeeds, and tests neither the distance nor the
facing again. A target that is just sitting down or getting up is first made to get up, and that
update has no try. This full version never stops the player's sleep or wait.

When the target is the player, each try also needs these, most likely: a line of sight to the
player, a player who stands or sits fully and is not deep in water (0.875 or more), and an actor
that is not sitting down or getting up. One more test is not known.

## Counting

Without the input, Number to Activate is 1. A count of 0 or less at the start succeeds at once, with
no walk and no activation.

Each activation of a target that is not an actor takes from Number to Activate the smaller of the
count left and the target's item count. The count drops even when the activation is refused, and a
refused activation is not tried again.

The repeats of the `ActivateSpecialFurniture` template come once in each update, and they send no end
event ([when a package ends](package-steps.md#when-a-package-ends)).

An actor target is not counted. Its first successful activation ends the procedure with success,
also when the number is above 1. The actor itself as the target counts one use, with no activation.

| Target | Its item count |
| --- | --- |
| A placed reference | The size of its stack, else 1 |
| A container, or an actor that holds items | How many of the wanted object it holds |

A container that is itself the single target is looked at for its own base, which it does not hold.
When it already has contents data, the count drops by 0: the activation happens, but the procedure
most likely ends as failed.

With a count left, the next target is the next entry of an object list, such as the list of a
[Find](find-procedure.md). The first entry is dropped, entries whose reference is gone are passed
over, and the order is that of the list. The game does not look for activate children and makes no
new search. A target input that names one reference has no next target, so the procedure fails.

A later ordinary target gets no activate action and no 1.0 s wait, because the procedure does not
start those again. Most likely the actor also does not walk to it, and activates it from where it
stands.

Each start of the procedure takes a new count from the package, also when a Sequence with the repeat
flag starts it again. `ActivateSpecialFurniture` is such a Sequence: the actor already sits in the
target, so each new start counts one and succeeds, and the actor stays seated. For a target such as
a lever nothing stops the repeat, so the actor most likely uses it again and again.

The procedure fails at once when the target is missing, deleted, or disabled, or when the target's
base object is the procedure's own object filter and that reference is dead, or destroyed for an
object. No retry interval for busy furniture was found.

As the last step of a package, a finished Activate step gets
[one more update after another](package-steps.md#a-repeat-of-the-last-step). For an object or
furniture that is a success and nothing else: no walk and no activation. An actor that left the seat
does not go back. An actor target is activated again at each update, and walked to when it is out of
reach.

## A blocked path

While the path has failed and the target is still valid, the procedure plans the path again on
later updates. It has no retry timer, no give-up time, and no time-out failure of its own.

## Low process levels

The procedure runs in full at the High and Middle-high [process levels](ai-process-levels.md).
At Middle-low and Low it runs a cheap version with no animation and no wait:

- out of reach, it starts a simple move to the target; when the move cannot start, it takes the
  next target or fails;
- in reach, the first row of this table that fits decides.

| Target in reach | What happens |
| --- | --- |
| An object that is not an actor | It is activated at once. Furniture is only counted, without the actor sitting |
| The actor itself, when the target input is "self" | One use is counted |
| The player, while a sleep or a wait runs and no fast travel | The rest is stopped. Nothing is activated or counted |
| An actor that the step names directly, not the player | It is passed over, also when it is dead. The next target is taken. With no next target the step fails |
| The player at any other time, named directly | Nothing. The step goes on |
| A dead actor that is a target only because it holds the wanted object | It is activated, and the count drops |
| A living actor that is a target for that reason | Nothing. The step goes on |

So a living actor is never activated at these levels. A single target reference has no next target,
so a step that names one living actor, not the player, fails as soon as it is in reach.

A stopped rest ends as "interrupted", and its hours left become 0. The game tests this again on each
update in reach.

Example: a courier at the Low level has an Activate step on the player. The player waits, and the
courier comes into reach. The wait ends, but the courier starts no talk.
