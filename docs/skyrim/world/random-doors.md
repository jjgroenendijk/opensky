---
type: Game Behaviour
title: Random teleport doors
description: How a door with a destination list and no link finds a random matching door, links to it both ways, and where the player lands.
tags: [engine, doors, cells, travel]
---

# Random teleport doors

A random door has no fixed destination. The first time it is used, it finds a matching door in
one of its destination cells or worldspaces, links to it, and sends the player there.

## Which doors are random

A door is a random door when its base `DOOR` record has a `TNAM` destination list. There is no
flag. The reference acts as a random door only while it has no `XTEL` teleport link.

## Finding a target door

1. The source location is the used door's own worldspace, or its interior cell.
2. The door's destinations, cells or worldspaces, are tried in random order, each at most once. A
   destination equal to the source is skipped.
3. In each candidate cell, or in a worldspace's persistent cell, the game collects doors that pass
   the [checks](#checks-on-the-target-door).
4. One of them is picked at random.
5. The player remembers one destination index for each base `DOOR` record, not for each reference.
   A door found at that index is thrown away and the search goes on. It is not kept as a last
   choice.
6. After every search, also a failed one, the last index tried is stored.

So a record with one destination works once: a second search from another reference of that record
fails. When a door is found, the two doors are linked both ways, and the teleport goes ahead.
Otherwise the failure message shows, and the player stays.

```mermaid
flowchart TD
    A[Player activates a door] --> B{Base DOOR has TNAM<br/>and reference has no XTEL?}
    B -- no --> N[Normal door: use its link]
    B -- yes --> C[Shuffle the destinations]
    C --> D{Destination left to try?}
    D -- no --> F[Store the last index tried,<br/>show the failure message]
    D -- yes --> E[Collect doors there that pass the checks]
    E --> G{Any door, and not at the<br/>remembered index?}
    G -- no --> D
    G -- yes --> H[Pick one at random,<br/>store the destination index]
    H --> I[Link both doors both ways]
    I --> J[Teleport the player]
```

An NPC that uses a random door runs the same search, with the same remembered index. When it fails,
the failure message shows on the screen too. An NPC plans no path through a random door before it
is linked.

### Checks on the target door

The target door passes when all of these hold:

- it is a door with a destination list, and the list has the source;
- it has no teleport link;
- it is not disabled, not deleted, and not marked as destroyed or taken.

The enable parent is not asked by itself. Only the door's own current disabled mark counts, and the
parent sets that mark on its children. In a worldspace only the persistent cell is searched. One
door is picked at random among those that pass. The two doors are linked only when neither has a
link and they are not the same door. Nothing removes a link once it is made.

The failure message is `sRandomDoorTeleportFailureMessage`, "This door leads nowhere.". It shows
before any fade, with no cover.

A rider is refused only by an automatic door, with `sNotAllowedToUseAutoDoorsWhileonHorse`.

## Where the player lands

The player lands at the target door's random teleport marker (`XRTM`), with its position and full
rotation, when it has one. Otherwise the player stands in front of the target door and faces away
from it, with no pitch or roll:

| Target door | Distance |
| --- | --- |
| Ordinary | 150 (built into the game, and no master changes it) |
| Automatic | The larger of 150 and `fAutoDoorActivateDistance` + 100: 350 + 100 = 450 with the masters |

"Automatic" is read from the door where the player lands, not from the door that was used. "In
front" is the door's own −Y side: the direction is the door's heading + 180 degrees, and the player
faces that way. Z is the door's Z. Example: from an ordinary door at (0, 0, 0) with heading 0, the
player lands at (0, −150, 0) with heading 180.

The way back uses the same rule at the first door.
