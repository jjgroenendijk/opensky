---
type: Game Behaviour
title: Loading of animation clips
description: "When the game loads and frees a clip file, what a clip does while its file loads or is missing, and the clip sets that load before they are needed."
tags: [engine, animation, havok, behavior]
---

# Loading of animation clips

A clip generator in a [behaviour graph](behavior-clips.md) plays an animation file. This page says
when that file is in memory. An *actor* here is an NPC, a creature, or the player. An *object* is
anything else with a graph, such as a door, a trap, or a spell effect.

## Load and release

The project of an actor gives only a list of file names. A file loads for one of two reasons:

- a clip generator that needs it activates, or
- it is in a [clip set](#clip-sets) that the actor holds or asks for.

There is one copy of each file for the whole game. All actors and all projects share it. The copy
stays while something holds it: a generator that plays it, a clip set, or a load in progress. A
generator lets go when it deactivates, and also when the graph of its actor goes away.

A file that nothing holds is not freed at once. The main loop has seven clean-up jobs and runs one
in each frame. One of them frees files, and it frees a file at its second visit. So the file goes 7
to 14 frames after its last holder. When something asks for it before that, it is used again without
a load.

There is no limit on the number or the size of loaded clips, and the game never refuses to load one.

Clips that generators ask for load one at a time. The file with the most waiting generators is next.

## A clip without an animation

A file can be missing, and an actor's character file can leave a clip out of its list. The clip then
has no animation, and acts as a clip of 0.01333 s:

- It writes no bones. In a blend, a bone that one child leaves out takes its full value from the
  children that write it. A bone that no child writes gets the reference pose of the skeleton.
- A play-once clip reaches its end after 0.01333 s, and fires its authored triggers. That is its
  first update, or its second above 75 frames a second.
- A looping clip stays at its start time and fires no trigger of its cycle. Acyclic triggers still
  run on their own clock.
- It has no annotations.
- It moves the actor by zero. In a blend this zero counts with the clip's normal weight, so it can
  slow the actor.
- In a synchronised blend its weight for the shared cycle is 0.

The game looks for a missing file again each time the generator activates.

For an object, a clip outside the list is different. The game loads it together with the project,
from the path that the clip itself names, and the project holds it.

## While a clip loads

A clip that waits for its file acts as a clip without an animation. Its generator tests the load at
every update. When the file is there, the clip activates again in the same update: it starts from
its normal start time and plays whole. So its authored triggers can fire twice, once in the wait and
once in the play.

A play-once clip that already played to its end in the same graph fires no trigger in a later wait.

When the generator deactivates first, it stops waiting. The load goes on only when something else
wants the file.

A [paired clip](paired-animations.md) does not start in the wait. No time passes and no trigger
fires until its file is there. The place where the pair starts is read from the clip only if it is
in memory at that moment; if not, there is no offset. When the file is missing, the clip starts
without an animation.

## Clip sets

The waits above are rare, because the game loads most clips of an actor before it needs them. The
[animation set data](../formats/animation-data.md#animation-set-data) lists the files. The graph is
not searched.

### How a set is found

The game looks for a set with an event name. For a weapon set it also gives the two hand types.

1. It takes the sets of the actor's project in file order.
2. The set must list the event as a trigger. A set without triggers is the **base set**, found with
   an empty event.
3. Every condition of the set must hold. A hand type comes from the request, and any other variable
   from the running graph. Without a graph, such a condition fails.
4. The first set that passes is used.

When no set passes, nothing is loaded and nothing waits. A project with exactly one set is the
exception: the request then holds one small stand-in clip, so the event still goes through the
queue. 40 of the 49 vanilla projects have one set. An example is the wolf, whose base set holds all
of its 78 listed clips.

### Hand types

| Value | The hand holds |
| --- | --- |
| 0 | nothing |
| 1 to 7 | a sword, dagger, war axe, mace, greatsword, battleaxe or warhammer, bow |
| 8 | a staff |
| 9 | a spell |
| 10 | a shield |
| 11 | a torch |
| 12 | a crossbow |

The event of a weapon set is the event of the idle that the draw action would choose for the actor,
such as `WeapEquip` or `Magic_Equip`. When the weapon is out, it can be the idle of the forced equip
action. Example: a sword in the right hand and an empty left hand give `WeapEquip` with 0 and 1,
which is the set `1HMSolo` with 178 files.

### What is in the sets of a human

| Clips | Set |
| --- | --- |
| Stand, walk, run, sprint, turn, sneak, jump, swim, stagger, bleedout, shout | base |
| The armed versions of these | weapon |
| Attacks, blocks, recoils, spell casts | weapon |
| Idles, furniture entries, turns at the start of a path | one small set each |
| Most kill moves | `null`, which nothing asks for, so they load when they play |

### When an actor holds them

| Set | Asked for | Let go |
| --- | --- | --- |
| Base | with the 3D of the actor | when its graph goes away |
| Weapon | with the 3D, and at a change of the hand types, a mount, or a dismount | when a new one replaces it, or its graph goes away |
| Idle | when an idle is queued | when the set of a new idle replaces it, or 1.0 s after the game stops the idle |
| Furniture | at an instant entry, or when the path to the marker is made | when another replaces it, or the use is cancelled |
| Turn | when its idle is chosen | when path following goes on after the turn, or at a new path or a stop |

The 3D of an actor waits for its base set and its weapon set. After a save is loaded it does not
wait.

Sets load one at a time, in this order: an instant furniture entry, the weapon set of the player,
that of an NPC, the idles, entries, and turns of the player, those of NPCs, and last the base sets
after a save is loaded.

The two graphs of the player are asked together. Each uses the sets of its own project, and an event
waits for the clips of both. When only one project has a set for it, the event waits for that one.

### A change of weapons

```mermaid
stateDiagram-v2
    Held: Set of the hands held
    Wait: Old stance, new set loads
    Fade: New set held, old one kept
    Held --> Held: change with equal hand types
    Held --> Wait: other hand types
    Wait --> Wait: hands change again, old request cancelled
    Wait --> Fade: set ready, weapon out
    Wait --> Held: set ready, weapon away
    Fade --> Held: 0.5 s passed
```

In the wait, the hand types of the graph do not change and no equip animation plays. When the set is
ready, the game writes the hand types and plays the animation. The change goes on without a wait
when no set is found, or when the actor holds no weapon set.

A change into a werewolf or a Vampire Lord loads the base set of the new race before the change.

A draw and an attack do not test the set. If a clip is not in memory, it loads when it plays.

### Events that wait

An idle's event goes to the graph when every clip of its set is ready. A set that lists no files,
such as `idle_A_pull_pants`, does not wait. The game tests this once per
frame, and there is no time limit. A file that does not exist is left out, so it does not block the
others. An instant furniture entry waits in the same way: the sit state and the place change at
once, and the actor keeps its pose until the event goes out.

For a normal furniture entry the set is asked for when the path to the furniture is made, with the
[entry idle](../world/furniture.md#arriving-at-a-place) that is chosen then. An actor that arrives
before its set waits at the marker.

A walker stands still until the set of the turn at the [start of its
path](../ai/static-pathing-patrols.md#start-moving-animation) is ready. The turn's set does not get
the extra 1.0 s of an idle.

### When the actor changes

| Event | Requests and sets |
| --- | --- |
| Death with an idle that waits | The set can still arrive, but the idle does not play |
| Death at furniture, or on the way there | The furniture set or its request is let go |
| Disable, or leaving the highest AI process level | Waiting idles, turns, and furniture entries are dropped. A seated actor most likely keeps its furniture set |
| Unload | The base and weapon sets are freed |
| Race change | The graph is built again, with sets of the new race. For a beast form the new base set loads before the change |
| A second weapon change during the wait | The first request is cancelled, and the actor changes only to the last weapon |

The 1.0 s of an idle's set starts when the game stops the idle. An idle that ends by itself starts
no timer. Its set stays until another replaces it, or until 1.0 s after the next stop by the game,
such as the end of a part of the package. Example: an idle ends by itself at 10 s and the package
part at 40 s, so the set goes at 41 s. After an instant stop that the graph accepts, it starts only
when the actor moves at 5 units a second or more, or turns by 1 degree or more. This holds for an
actor whose movement drives its animation. In the other case the game sends
`StartIdleAnimationDriven`. When the graph takes it, the set stays until another replaces it, and
when the graph refuses it, the 1.0 s starts at once.
