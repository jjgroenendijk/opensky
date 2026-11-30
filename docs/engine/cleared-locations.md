---
type: Subsystem
title: Cleared locations
description: When a location turns cleared in the game - which boss references count, how old a
  death may be, what plays when it turns cleared, and what a script clear does.
tags: [engine, locations, music, cell-reset, papyrus]
---

# Cleared locations

A location is cleared when every boss in it is dead. A cleared location plays the dungeon cleared
music once, counts toward the "Dungeons Cleared" statistic, and respawns more slowly
([cell reset](cell-reset.md)).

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
  the boss is in the player's current location. In the reference game the death of another
  actor of the location ran no check (below).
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

## Turning cleared

When the state goes from not cleared to cleared:

- If the location has the clearable keyword (`DOBJ` `KWDO`), the game plays the dungeon cleared
  music (`DCMS`, [music](music.md#special-music)) and sends the location cleared event.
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

## Seen in the reference game

Through the bridge's `cleared` flag, on 2026-11-06 and 2026-11-14:

- Bleakcoast Cave and Broken Helm Hollow, one boss each: disabling the boss left the location
  not cleared. No boss was counted, so the state stayed.
- Broken Helm Hollow: enabling the boss again and killing it cleared the location at once, and
  the cleared music played.
- Graywinter Watch, two bosses: one disabled, then the other killed: cleared.
- Gallows Rock, where one boss starts disabled: the other killed: cleared.
- Halldirs Cairn, two bosses, both enabled: one killed: not cleared.

On 2026-11-30, in Embershard Mine (three bosses, clearable), with console `kill`, `disable`,
and `resurrect` lines and a script `Location.SetCleared` call run through the bridge, reading
the flag after each step:

- With every actor dead in the save, a boss resurrected: not cleared, as the turn-back rule
  says.
- One boss killed, the other two disabled, then a bandit killed: not cleared.
- Both bosses enabled again and killed: cleared when the last one died, and
  `MUSDungeonCleared` was queued.
- One boss resurrected and disabled, then a bandit resurrected and killed: not cleared.
  Another boss then resurrected and killed: cleared, with the music. So the disabled boss was
  left out, and only the boss's death ran the check.
- `SetCleared(false)` with every counted boss dead, then a bandit killed: still not cleared.
- `SetCleared(true)`: cleared, and no music was queued.

The same day, in Hollyfrost Farm (one boss, no clearable keyword), killing the boss cleared
the location and queued no music.

An earlier try the same day did clear Embershard on a bandit's death. There the boss's kill
and the two disables ran in one batch right after `coc`, so the boss's own check most likely
ran after the disables.

## Where OpenSky differs

- OpenSky runs the forced checks after a boss's death and after a resurrect, as the game does.
  It does not run the stamped check of a quest's location fill, so it does not age a death.
- A resurrect counts; a reset of an actor does not run the check.
- OpenSky's maps do not add the word "Cleared".
