---
type: Game Behaviour
title: Find procedure
description: "What an AI package Find procedure searches: the cells, the radius, what it skips, how it sorts the list, how often it looks, and when it ends."
tags: [engine, ai, packages]
---

# Find procedure

Find fills an object list that a later procedure uses, such as an Acquire
(<https://ck.uesp.net/wiki/Find_(Procedure)>). It has five inputs: the location, the target
selector, the object list, "search the actor's own inventory", and "randomise the list". The number
of objects wanted, such as "NumFoodItems", belongs to the Acquire step.

## Where it looks

- **Interior:** every reference of that one cell that is in memory.
- **Exterior:** the cell of the centre, then square rings of loaded cells round it. It stops after a
  ring with no cell in range. The world's persistent cell comes last.
- So a reference of a cell that is not in memory is found only when it is a persistent one of the
  worldspace.
- The limit is the straight 3D distance from the location's centre. A whole cell has no limit. A
  location at a reference with radius 0 uses the smallest radius of its
  [kind](../scripting/game-setting-rules.md#arriving-at-a-furniture-or-marker): 50 for a marker, 150
  for furniture, and 100 for any other reference.
- A selector of kind 0, 3, or 4 names one reference. Only that one is tested, with no radius. Kind 6
  puts the actor itself in the list.

Containers and other actors are searched for items too, but not the player. They must be in the same
cell or worldspace. This happens for kind 1, and for the object types that can be carried.

## What it skips

- the actor itself, and deleted and disabled references;
- references with a mark that most likely means "temporary";
- books that cannot be taken, and lights that cannot be carried;
- furniture that someone else owns, that has no free place, or whose keyword the actor lacks;
- for a child, some furniture and most likely activators without the
  ["Child Can Use" flag](../world/furniture.md#record-flags).

It does not skip things that others own, or dead actors. They only come later in the list, and the
Acquire step decides about stealing.

## The order of the list

The list is sorted by class, and inside a class by the 3D distance from the actor, nearest first:

| Class | Things |
| --- | --- |
| 0 | In the actor's own inventory, with distance 0 |
| 1 | In the world, and the actor may take it. Also in a container with no contents data of its own |
| 2 | In a dead actor, or in a container with no owner faction or one the actor belongs to |
| 3 | In the world, and owned by someone else |
| 4 | On a living actor and not worn, or in a container of another faction |
| 5 | On a living actor and worn, or marked as worn in an owned container |

The own inventory is searched when that input is true or missing. The search comes after the world,
but its items sort first. With "randomise the list" the list is shuffled, but own items stay first.

Example: a hungry actor has an apple in the pack. A bread that belongs to nobody lies 200 units
away, and an innkeeper's cheese 50 units away. The list is apple, bread, cheese.

## How often, and the end

- At the High and Middle-high [process levels](ai-process-levels.md) it searches at its first
  update. The game allows only a limited number of searches in a frame, so the search can come a
  little later. How many is not known.
- It collects everything that matches and does not stop at a number.
- When it finds nothing, it looks again after a random 3 to 5 s, and keeps running. It also keeps
  running while the location is not ready.
- At the Middle-low and Low levels it does not search the world for kinds 1 and 2, except when the
  game places the actor at the start of its package.
- It succeeds when the list has at least one entry. It fails when the selector or the object list is
  missing.

What each object type number matches is on the
[packages](../formats/packages.md#pkcu-and-public-data) page.
