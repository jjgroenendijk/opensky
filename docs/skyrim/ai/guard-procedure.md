---
type: Game Behaviour
title: Guard procedure
description: How far a guard warns and attacks, how its warnings count, and which actors it takes for an intruder.
tags: [engine, ai, packages, crime]
---

# Guard procedure

A guard watches an area, warns an actor that comes too near, and attacks after the last warning.

## Distances and warnings

The Guard procedure reads RestrictedArea, SuspiciousOf, WarnOnlyRadius, and
ImmediateAttackRadius, in that order (<https://ck.uesp.net/wiki/Guard_(Procedure)>). It looks for an
intruder at each update, but only at the High [process level](ai-process-levels.md). The guard then
warns by the [aggro radius](aggro-radius.md) rules, with these distances:

| Distance | Value | Without the input |
| --- | --- | --- |
| Warn | WarnOnlyRadius | The radius of RestrictedArea |
| Warn or attack | The radius of RestrictedArea | |
| Attack at once | ImmediateAttackRadius | 0 |

- They are 3D distances from the area's centre reference, not from its edge. An area with no
  reference is measured from the guard itself, and follows it. Its radius stays the same, and for a
  point the point's cell also counts as inside while the guard warns.
- A whole cell has no limit: the intruder is always inside, every warning counts, and
  WarnOnlyRadius does nothing. ImmediateAttackRadius still works, from the guard.
- The first search for an intruder uses the place's own point. The largest of the area's radius,
  WarnOnlyRadius, and ImmediateAttackRadius is the limit, both flat and in height, and a point's
  area radius is at least 100 units. The guard must be in the point's cell or worldspace. For a cell
  the search takes in everybody the guard detects.
- The first choice is the first match in the guard's own detection list, not the nearest. While it
  warns, the guard looks through the list again at each update. It changes to another actor that
  passes the same tests and is nearer to the centre, measured flat, than the present intruder.
- The guard draws its weapon (graph event `WeapEquip`). A timer starts at 0, and each time it
  reaches `fWarningTimer` seconds (5) the guard says a `TRES` trespass line and the timer starts
  again. So the first line comes after 5 s.
- A warning needs the guard to face the intruder within 20 degrees (80 while moving) and to detect
  it at that moment. If not, there is no line and no count, and the guard tries again at each
  update.
- How far the guard turns depends on its weapon and its race, as in the
  [aggro radius](aggro-radius.md).
- Only warnings inside the area's radius count. The guard attacks when the timer ends after more
  than 2 counted warnings, so after the third. In the ring outside the area it warns for ever.
- When the intruder leaves all distances, the count goes back to 0 and the guard sheathes
  (`Unequip`), unless its package has the weapon drawn flag. It then picks its package again and
  searches again. Both event names were read from the human graph of the install.
- `fAITrespassWarningTimer` belongs only to trespass in a home. `iGuardWarnings` (2) is in
  `Skyrim.esm`, but only code that never runs reads it.
- When the guard warn list (`GWOR`) gives a valid package, that package runs in place of the
  warning. The intruder is its threat, and the area's reference its guarded place.

## Who is an intruder

An actor is an intruder when it passes these tests, in this order:

1. It is not the area's centre reference.
2. It is not dead or dying.
3. It is not knocked down, paralysed, or unconscious.
4. It matches SuspiciousOf (the table below).
5. The guard detects it now, or detected it less than `fWarningTimer` seconds (5) ago.
6. It is inside the search limit above, flat and in height.
7. When the centre reference has an owner, the actor may not use the reference freely.
8. The [reaction test](aggro-radius.md) of the aggro radius says that the guard would attack it.

| SuspiciousOf | Who matches |
| --- | --- |
| No input, kind 0 with a reference that is gone, or kind 1 with no form | Any actor |
| Kind 0, a reference | Only that reference |
| Kind 1, a faction | A member with rank 0 or higher |
| Kind 1, an `NPC_` | An actor whose own base it is |
| Kind 1, a form list | An actor that matches any entry, also in a list inside the list |
| Kind 1, any other form | Nobody |
| Kind 2, value 0 | Any actor |
| Kind 3 | The guard's linked reference; without a link, any actor |
| Kind 4 | The reference of the alias |
| Kind 6 | Only the guard itself |
| Any other kind | Nobody |

- **Owners.** Test 7 takes the owner of the centre reference. Without one it takes the owner of the
  linked load door, and then the owner of the cell or encounter zone. This last step is left out for
  furniture, doors, and activators. The owner, and a member of the owner faction with the needed
  rank, are no intruders. For the player the usual rules of use count too, such as a rented bed or a
  friend's things. Without a centre reference, or without an owner, nobody is let through this way.
- **Allies and friends** of the guard are no intruders because of test 8, not by a rule of their
  own. This does not hold when the actor or the guard has Aggression 3.
- **The player's teammate** is judged as if it were the player. A guard that is itself a teammate
  takes only a target in combat with the player or with the guard.
- **Children** have no exception, and an actor already in combat with the guard is not left out.
- The guard never picks itself, most likely because it is not in its own detection list.

The tests run when the guard chooses an intruder, and not again for the present one. While it warns,
each update checks only that the intruder exists, is not dead, dying, knocked down, paralysed, or
unconscious, and was detected in the last 5 s. When a check fails, the warning ends and the guard
picks its package again.

An NPC gets the same warnings and the same attack as the player. An attack on the player also marks
the guard as angry with the player.

Example: SuspiciousOf is `PlayerFaction`, and the area's centre is a chest with an owner. A bandit
comes near and gets no warning, because he is not in the faction. The player gets one.

## Examples of the times

Example: an intruder stands in the area. The guard warns at 5, 10, and 15 s and attacks at 20 s.
Example of the first search: a point with an area radius of 512 and a WarnOnlyRadius of 1,024 is
searched up to 1,024 units flat and up to 1,024 units up or down.

`GetTrespassWarningLevel` gives the counted warnings. In a home owner's trespass package it gives
that package's own count, one more for each spoken line, and in any other package -1. The graph
event names are the vanilla ones as far as known; they are not in an open spec.
