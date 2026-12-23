---
type: Game Behaviour
title: Music playlists
description: How the game chooses a music type for the current cell, the combat, scripted, special, and
  discovery music, playlist order and flags, track types, crossfades, ducking, palettes, and
  cue points.
tags: [engine, audio, music, playlists]
---

# Music playlists

## Choosing a music type

Selection checks four links, most specific first, and takes the first that names a `MUSC` the
store has:

```text
CELL XCMO -> LCTN NAM1 (the cell's location, then its parents)
           -> REGN RDMO (the first that resolves, among the cell's XCLR regions)
           -> WRLD ZNAM
```

The cell's location is chosen as for the [local map title](../ui/local-map.md#title): the encounter
zone's location, else the cell's own ([locations](../formats/locations.md)), else, outdoors, the
world's. A location without its own `NAM1` takes that of its parent, then its parent's parent, and
so on. In `Skyrim.esm`, 8 of 638 `LCTN` records have a `NAM1`. They are dungeons, such as
`MzulftLocation` with `MUSDungeon`, and farms with `_NONE`. A location that names `_NONE` selects
that silent playlist and so silences its region's music, which is what the record asks for.

Most interior cells of these locations set their own `XCMO`, so the location matters mainly in
exterior cells with no `XCMO`, such as the `MzulftExterior` cells.

A link to a missing record is skipped. It does not mean "no music", so a broken override in a
mod cannot silence the world. Regions are checked in the cell's `XCLR` order, so the choice is
the same every time when two regions both have an `RDMO`. With nothing to select (no music data,
no link, or a playlist with no playable track) the result is silence, and the director stops.

## The states

In the game, `MUSCombat` ducks the playing track by 100 dB over 1 s. That track keeps running under
it. When combat ends, the track fades back over 4 s from the place it has reached, or a new track is
picked if it ended ([the game's music list](#the-games-music-list)).

### Scripted music

Scripts add music with `MusicType.Add()` and take it away with `MusicType.Remove()`. The game
keeps every type in one priority list ([the game's music list](#the-games-music-list)). The
type with the best `MUSC` priority (`PNAM`, 1 is the best) plays over the cell's music. On a tie
the entry already on top keeps playing; a newer one does not win. A type without `PNAM` has
priority 50; every vanilla `MUSC` has a `PNAM`. A cell change only updates what the list
returns to. Removing the playing type plays the next top, or the cell's music when the list is
empty. Combat is priority 2 in the same list, so a priority 1 type plays over combat. The list
is not saved. An interface sound name that names a `MUSC` adds that type to the same stack
([sound names](../formats/sound.md#soun)).

### Dungeons

Dungeon music needs no state of its own. The dungeon interiors name it in their `XCMO`: on the
install, 95 cells name `MUSDungeon`, 114 `MUSDungeonFort`, 113 `MUSDungeonCave`, 42
`MUSDungeonIce`, 6 `MUSDungeonDLCVampireCastle`, and 16 `DLC2MUSDungeonApocrypha`. So the
interior state plays it, and combat returns to it.

### Special music

The default objects (`DOBJ`) name the music of single moments
([UESP DOBJ](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/DOBJ)):

| Tag | Moment | Vanilla `MUSC` |
| --- | --- | --- |
| `BTMS` | Battle | `MUSCombat` |
| `DTMS` | Death | `MUSSpecialDeath` |
| `LUMS` | Level up | `MUSSpecialSuccess` |
| `DCMS` | Dungeon cleared | `MUSDungeonCleared` |
| `SCMS` | Success | `MUSSpecialSuccess` |

Each plugin's `DOBJ` is merged by tag; the last plugin wins. A special moment plays one track
and does not loop. When the track ends, the music it interrupted comes back. A cell change during
the moment changes only what comes back. Combat has priority 2. So combat does not cut
`MUSSpecialSuccess` short, because its priority 1 is better. `MUSDungeonCleared` has priority 2,
the same as combat, so whichever of the two is already on top keeps playing.

The game follows these rules:

- The game starts `LUMS` when the level-up menu opens, not when the level is reached.
- No code in the game reads `SCMS`. The success music that plays in quests must come from
  scripts, through `MusicType.Add()`.
- `DCMS` plays when a location turns cleared and has the `LocTypeClearable` keyword
  (`DOBJ` `KWDO`). A location is cleared when it has at least one boss reference (`LRTB`)
  and every boss reference is done ([cleared locations](../quests/cleared-locations.md)).
- `DTMS` plays only if its `MUSC` has the "Plays One Selection" flag.

`MUSSpecialSuccess` has the flags "Plays One Selection", "Abrupt Transition", and "Ducks Current
Track", priority 1, and a ducking of 60 dB. The menu that opens on a skill increase plays the UI
sound `UILevelUp`, not music. The level-up music starts while the level-up menu is still open:
the music system keeps running while a menu pauses the world.

```mermaid
sequenceDiagram
    participant G as Game
    participant L as Level-up menu
    participant M as Music system
    G->>L: player opens the level-up menu
    L->>G: world pauses
    L->>M: start LUMS, MUSSpecialSuccess
    Note over M: keeps running while the world is paused
    M->>M: duck the current track, play one track
    L->>G: menu closes, world runs
```

### Discovery music

When the player discovers a map marker with a name, the game plays a discovery music type as a
special moment. The marker's `TNAM` type alone picks it, found by editor ID; the location's
keywords play no part:

| Marker type | `MUSC` |
| --- | --- |
| 1 (city) | `MUSDiscoveryCity` |
| 2 (town) | `MUSDiscoveryTown` |
| 4, 7, 8, 12, 15 (cave, Nordic ruin, Dwemer ruin, dragon lair, mine) | `MUSDiscoveryDungeon` |
| Any other | `MUSDiscoveryGeneric` |

The hold capitals use their own marker types (36 to 52), so Whiterun, Solitude, Falkreath, and
the others play the generic music. A marker without a name is discovered quietly. Combat music
blocks it. `MUSDiscoveryHighHrothgar` is not picked by this rule.

## Playlists

The winning `MUSC` gives an ordered list of playable tracks.

The Creation Kit wiki "Music Track" page (<https://ck.uesp.net/wiki/Music_Track>) gives the
track types:

| `CNAM` type | What plays |
| --- | --- |
| Single track | Its `ANAM` file |
| Silent track | Silence for its `FLTV` seconds, "periods of silence in between traditional Music Tracks" |
| Palette | Its children, in up to three layers at the same time. At `FLTV` − `DNAM` seconds every playing child fades out over `DNAM`; at `FLTV` the palette ends |

The wiki says a palette's layers play "simultaneously", and the game does so
([palettes](#palettes)). The game runs a child palette by its own clock and has no limit.

Order:

Each pick tests the conditions of the tracks at that moment.

**Without `Cycle Tracks`** the pick is random among the tracks whose conditions pass, without the
track that just played. When nothing else passes, the track that just played is tested, and plays
again if it passes. So a one-track type repeats. In a new game session the first `TNAM` track counts
as the one that just played, so it plays first only when no other track passes.

**With `Cycle Tracks`** the type uses a play order:

- The order holds all tracks, whatever their conditions. It is shuffled evenly, or stays in `TNAM`
  order with `Maintain Track Order`.
- Each pick takes the first track of the order that passes, and only that track leaves the order.
  Tracks that fail stay in their place for a later pick.
- What is left of the order survives when the type stops, leaves the list, and comes back. A new
  order is built only when the type starts from the list and the order is empty.
- A new order leaves nothing out, so its first track can be the one that just played.

Example: the order is A, B, C, and A fails. The first pick is B. If A passes at the next pick, A
plays, and C is last.

A type that finds no track is silent until it is started again. It keeps its place on top, and the
types below it do not play. A condition that starts to pass later changes nothing until another type
has had the top, or a script removes the type and adds it again. So a cycling type that stays on top
goes silent when no track left in its order passes, even when a used track would pass.

What happens at the end of a track:

- `Plays One Selection` (`0x0001`), and every special moment: leave the list. When no track could
  play, the type does not leave the list; it stays on top and is silent.
- Any other type: pick again.

## Finding the shipped file

On the shipped install, a music track's name is not a file that exists. All 242 distinct `MUST`
`ANAM` and `BNAM` names in `Skyrim.esm` end in `.wav`, but all 269 archive entries under `music\`
are `.xwm`. Vanilla `SNDR` sounds are the other way: they really are `.wav`, and need no rule.

## Crossfades

In the game, the new music does not fade in: it starts at full volume. The outgoing type fades
over the larger of its own `WNAM` and 4 s; the new type's `WNAM` is not used. "Abrupt
Transition" has no effect. A track with cue points or a palette delays the new music
([the game's music list](#the-games-music-list)).

## The game's music list

The game follows these rules.

### The priority list

- The list is a priority heap. Priority 1 is the best. Only the low byte of the `PNAM` priority
  is kept.
- On a tie, the entry already on top stays on top.
- The list always holds a built-in "no music" entry with priority 100. A type with priority 100
  ties with it and usually never plays.
- Adding a type that is already in the list, and not stopping, adds a second copy.
- A type with `Does Not Queue` (`0x40`) is dropped unless its priority number is smaller than
  the priority of the current top entry. Without it, the type always joins the list.

On each update, when the top entry is not the playing type:

- If the new top has `Ducks Current Track` (`0x20`), the playing track is ducked over 1 s, and
  the new type starts at once.
- Otherwise the playing type is asked to stop, with a fade of the larger of its `WNAM` and 4 s.
  The new type starts when the old track reports done. A single track without cue points reports
  done at once, so the new music starts in the same update while the old one fades under it. A
  track with cue points reports done after its cue point and finale steps. A palette reports
  done after its full `FLTV`. A silent track reports done at once.
- The new track has no fade-in. Any ducking it still has fades back over 4 s.

The interrupted type stays in the list unless it was being removed. When it is on top again, a
ducked type fades back up, and a stopped type starts again with a new pick. When a "plays one
selection" type ends, it is removed from the list, and the next top entry plays. When only the
"no music" entry is left, there is silence.

### Ducking

- The fade-down time is 1 s and the fade-back time 4 s. Both are INI defaults of the audio
  section, not game settings.
- The ducking value (dB × 100) is subtracted from the sound's level in hundredths of a dB:
  level = 2000 × log10(base volume) − ducking − other attenuations, capped to −10000 to 0, and
  gain = 10^(level / 2000). So 6000 gives −60 dB, a gain of 0.001.
- The fade is a straight line in dB over the fade time, not in amplitude. The shortest fade is
  100 ms.
- A new ducking value replaces the old one as the target; values do not add up.
- A plain fade-out moves the level to −40 dB and then stops the sound. So a track ducked by 60 dB
  that is then faded out rises to −40 dB during the fade.
- The ducked track keeps playing and its position moves on. Only the type on top is updated, so
  its loop jumps, cue point checks, and next-track choice wait. If it reaches its end while
  ducked, it goes quiet; on top again, it fades back over 4 s and then picks a new track.
- Only single tracks are ducked. A palette or a silent track ignores ducking, so an exploration
  palette keeps sounding at full volume under a ducking type.

### Palettes

- A palette has at most three layers, played at the same time. A null entry in `SNAM` moves on
  to the next layer. A leading null leaves layer 1 empty, and two nulls in a row make an empty
  layer.
- When the palette starts, each layer picks one child. The pick is random among the children
  whose conditions pass, with the player as subject and target; a child with no conditions
  always passes. With more than one child, the child that just played is left out, also when no
  other child passes. When a child ends, its layer picks again at once. If it finds none, the layer
  stays silent and tries again on each update.
- When the palette starts again, a layer also leaves out its last child of the run before. If it
  finds none, it forgets that child, so the next update can pick it.
- `FLTV` and `DNAM` belong to the whole palette. On load, `DNAM` is cut down to `FLTV`. Time is
  real clock time from the palette's start, without paused time. At `FLTV` − `DNAM` the palette
  asks every playing child to stop, with a fade of `DNAM` seconds, and starts no new child. At
  `FLTV` it is over. With `FLTV` 0 or missing, it ends almost at once.
- A child palette runs by its own `FLTV` and `DNAM`, until the outer palette stops. Then its
  children fade over the outer `DNAM`, and its own clock no longer counts. Children that already
  fade keep their fade.
- A child silent track holds its layer silent for its own `FLTV`.
- At the outer `FLTV` nothing is cut. A child without cue points has faded out by then. A child
  single track with cue points gets no cue point stop and no finale: it plays on to the end of its
  file, also under the next music.
- Only `FLTV` running out ends a palette. A stop request fades its children, but the palette
  reports done only when `FLTV` has passed. So a palette stopped early leaves the list waiting,
  silent, until its full `FLTV` is up.
- A palette does not loop by itself. Its music type picks the next track, which may be the same
  palette again.
- The game has no depth limit and no loop check for nested palettes.

### Stops, finales, and loops

A normal stop of a playing type happens when a type with a better priority and without
`Ducks Current Track` reaches the top, when the playing type is removed (a script's `Remove()`,
combat music ending, a combat reset), or when it is added again while it stops. Menus do not stop
music; it pauses only on its pause event, such as the game window losing focus.

- A track without cue points fades over the larger of its type's `WNAM` and 4 s.
- A track with cue points (`FNAM`) waits for the first cue point after its position, until
  playback is within 50 ms of it. With a `BNAM` finale, the main file fades out over 6 s and the
  finale rises from -40 dB to its full level over 3 s, in a straight line in dB; both times are
  INI defaults. Without one, playback jumps to
  the last cue point and plays on. The track is done when the main file stops, so the next type
  can start while the finale still sounds.
- With no cue point after the position, the track plays on to its end.
- A track paused during a cue point stop fades out over 500 ms and is done at once. A stop asked
  while the track is paused fades instead of using cue points.
- A loop (`LNAM`) jumps only while the track plays normally and is on top. Resuming after a pause
  sets the counter back to the full count. Any stop ends the looping at once.

### Combat music

When battle music becomes wanted ([combat strength](../combat/strength.md)), the game adds `DOBJ`
`BTMS` (vanilla `MUSCombat`) to the same list, by the same path as scripts. `MUSCombat` has
priority 2, flags `0x24` (Cycle Tracks and Ducks Current Track), ducking 100 dB, and `WNAM` 9. On
top, it ducks the playing track by 100 dB over 1 s and starts at once at full volume. Below a
priority 1 type, it waits in the list. When music is no longer wanted, after the 5 s stop timer,
`BTMS` is removed and its track stops by cue point and finale. A full combat reset removes it the
same way. Loading a save during combat adds it again.
