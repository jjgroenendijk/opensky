---
type: Game Behaviour
title: Cleared locations
description: When a location turns cleared in the game - which boss references count, how old a
  death may be, what plays when it turns cleared, and what a script clear does.
tags: [engine, locations, music, cell-reset, papyrus]
---

# Cleared locations

A location is cleared when every boss in it is dead. A cleared location plays the dungeon cleared
music once, counts toward the "Dungeons Cleared" statistic, and respawns more slowly
([cell reset](../world/cell-reset.md)).

## The boss record

The game keeps a saved record for each reference: a dead flag, a disabled flag, and a time stamp
in game hours.

- A death sets the dead flag and the stamp. A resurrect or a reset clears the dead flag.
- `Disable` and `Enable` set and clear the disabled flag. A reference with an enable parent uses
  the parent's state instead.

The bosses of a location are its special references with the location ref type Boss (`DOBJ`
`LRTB`).

## Checking a location

A location has two saved flags: cleared, which is its state now, and ever cleared, which stays
set once the location was cleared.

A check runs in three cases:

- Forced, without a stamp: a boss of the location dies while the location is not cleared and
  the boss is in the player's current location. The death of another actor of the location runs no
  check.
- Forced, without a stamp: such an actor is resurrected or reset while its location is
  cleared.
- With the game hour as its stamp: a quest's location fill asks whether a location is cleared.
  The answer is kept for the rest of that game hour.

For each boss:

1. A disabled boss is left out. It counts neither as done nor as blocking.
2. Any other boss is counted. It is done when its dead flag is set.
3. When the check has a stamp, the death must also be no older than 240 game hours, or 720 when
   the location is already cleared. A death stamp of "never" does not expire.

If at least one boss was counted, the location is cleared when every counted boss is done. So a
check can also turn a cleared location back to not cleared, for example after its boss respawned
or its death grew too old. With no counted boss, the state stays as it was. A deleted boss has no
special rule: it counts as alive unless it is also disabled.

Example: a cave has two bosses. One is dead and one was disabled by a quest. The disabled one is
left out, so one of one counted bosses is done, and the cave turns cleared.

```mermaid
flowchart TD
    A[Check the location] --> B[For each boss reference]
    B --> C{Disabled?}
    C -- yes --> B
    C -- no --> D[counted += 1]
    D --> E{Dead, and the death<br/>is recent enough?}
    E -- yes --> F[done += 1] --> B
    E -- no --> B
    B -- all bosses seen --> G{counted > 0?}
    G -- no --> K[Keep the old state]
    G -- yes --> H{done >= counted?}
    H -- no --> N[Not cleared]
    H -- yes --> Y[Cleared]
```

### How a death ages out

A death is stored with its whole game hour. When a quest looks for a location, the check takes the
current whole hour as its stamp. A death counts while 240 hours or less have passed, or 720 or less
when the location is cleared now. So at 241 (or 721) hours the boss counts as alive again. A death
with no stored hour never ages out. A check can therefore turn a cleared location back to not
cleared, while "ever cleared" stays set.

Example: a boss dies at hour 1000. A check at hour 1240 on a location that is not cleared counts it
as dead. A check at hour 1241 counts it as alive.

A reset of an actor runs the resurrect step, which clears the dead mark.

### How a death ages out

A death is stored with its whole game hour. When a quest looks for a location, the check takes the
current whole hour as its stamp. A death counts while 240 hours or less have passed, or 720 or less
when the location is cleared now. So at 241 (or 721) hours the boss counts as alive again. A death
with no stored hour never ages out. A check can therefore turn a cleared location back to not
cleared, while "ever cleared" stays set.

Example: a boss dies at hour 1000. A check at hour 1240 on a location that is not cleared counts it
as dead. A check at hour 1241 counts it as alive.

A reset of an actor runs the resurrect step, which clears the dead mark.

## Turning cleared

When the state goes from not cleared to cleared:

- If the location has the clearable keyword (`DOBJ` `KWDO`), the game plays the dungeon cleared
  music (`DCMS`, [music](../audio/music.md#special-music)) and sends the location cleared event.
  That event adds 1 to "Dungeons Cleared". The keyword must be on the location itself; its
  parent locations are not looked at.
- In every case, the "ever cleared" flag is set.

The game shows no HUD text when a location turns cleared. The word "Cleared" appears in two
places, and both read the ever cleared flag and the clearable keyword, so the word stays after
the location stops being cleared:

- the title of the local map of an interior cell: the cell name plus "Cleared";
- the world map: a second line "Cleared" under the marker's name.

```mermaid
stateDiagram-v2
    [*] --> NotCleared
    NotCleared --> Cleared: check finds every counted boss done
    Cleared --> NotCleared: check finds a counted boss not done
    note right of Cleared
        On entry: set ever cleared.
        With the clearable keyword: play DCMS
        and send the location cleared event.
    end note
```

## Scripts

Papyrus `Location.SetCleared(true)` sets the cleared flag and the ever cleared flag. `false` clears
the cleared flag and leaves ever cleared as it is. A script clear plays no music, sends no
event, so it does not count toward "Dungeons Cleared", and does not check the keyword.
