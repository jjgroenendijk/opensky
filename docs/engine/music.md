---
type: Subsystem
title: Music playlists
description: How a music type is chosen for the current cell, the exploration, town, interior,
  and combat states, playlist order and flags, finding the shipped file, and crossfades.
tags: [engine, audio, music, playlists]
---

# Music playlists

The music system turns the [music records](../formats/music.md) into music that follows the
streamed world. It has two parts, like [world sound effects](world-sfx.md):

- a selection step with no audio device, which picks a playlist from a context;
- a music director on the main actor, which owns the playing sources.

Playback and gain ramps are on the [world audio](audio.md) page.

## Choosing a music type

Selection checks four links, most specific first, and takes the first that names a `MUSC` the
store has:

```text
CELL XCMO  ->  LCTN NAM1 (the cell's location)
           ->  REGN RDMO (the first that resolves, among the cell's XCLR regions)
           ->  WRLD ZNAM
```

The cell's location is its `XLCN` link, else the location whose cell list holds the exterior
cell ([locations](../formats/locations.md)). Only the location's own `NAM1` counts, not its
parents'. No open source states the order or the inheritance, so both come from the data. In
`Skyrim.esm`, 8 of 638 `LCTN` records have a `NAM1`. They are dungeons, such as `MzulftLocation`
with `MUSDungeon`, and farms with `_NONE`. A child location repeats its parent's `NAM1`
(`FrostRiverFarmInteriorLocation` and `FrostRiverFarmLocation` both name `_NONE`), which would not
be needed if a child inherited it. A location that names `_NONE` selects that silent playlist and
so silences its region's music, which is what the record asks for.

Most interior cells of these locations set their own `XCMO`, so the location matters mainly in
exterior cells with no `XCMO`, such as the `MzulftExterior` cells. Whether the game puts the
location above the region there is not confirmed. Compare it with the game when you can.

A link to a missing record is skipped. It does not mean "no music", so a broken override in a
mod cannot silence the world. Regions are checked in the cell's `XCLR` order, so the choice is
the same every time when two regions both have an `RDMO`. With nothing to select (no music data,
no link, or a playlist with no playable track) the result is silence, and the director stops.

Cell streaming builds a music key from the center cell and sends it only when it changes. So a
frame with no change costs one comparison. The location is looked up only when the rest of the
key changes, or when the center cell finishes loading. It is sent from the same places as the ambience
context: each frame for an exterior move, and on entering or leaving an interior. Entering an
interior clears the old key first, so an interior entered twice still sends it.

## The states

Only one state is written anywhere in the records, so the others are derived:

| State | Derived from | Limits |
| --- | --- | --- |
| Interior | An interior scene is loaded | Wins over all others. An interior with a town playlist is still "interior" |
| Town | An exterior whose `MUSC` editor ID starts with `MUSTown`, ignoring case | A naming rule, not data. A renamed record, or one with no `EDID`, reads as exploration |
| Exploration | Every other exterior, also one with no playlist | The fallback. It does not prove an exploration playlist exists |
| Combat | The combat loop says so | Not derived from the cell. See below |

Combat does not come from the cell. When combat starts, the director selects the battle music
of the default objects (`DOBJ` `BTMS`, see below). A load order without it falls back to the
first `MUSC` whose editor ID starts with `MUSCombat` (ignoring case), found by FormID so the
choice is the same every run. In the game, `MUSCombat` ducks the playing track by 100 dB over
1 s. That track keeps running under it. When combat ends, the track fades back over 4 s from the
place it has reached, or a new track is picked if it ended ([the game's music list](#the-games-music-list)).
So a fight that started in a town ends with the town's playlist. A cell crossed during the fight changes what combat will return to, but
does not interrupt the fight music. A load order with no combat playlist keeps the current music and
says why. The `MUSCombat` prefix has the same limits as the town prefix. See
[combat](combat.md).

### Scripted music

Scripts add music with `MusicType.Add()` and take it away with `MusicType.Remove()`. The game
keeps every type in one priority list ([the game's music list](#the-games-music-list)). The
type with the best `MUSC` priority (`PNAM`, 1 is the best) plays over the cell's music. On a tie
the entry already on top keeps playing; a newer one does not win. A type without `PNAM` ranks
as 100, the lowest; that default is OpenSky's choice. A cell change only updates what the list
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

| Tag | Moment | Vanilla `MUSC` | OpenSky starts it |
| --- | --- | --- | --- |
| `BTMS` | Battle | `MUSCombat` | When combat music starts |
| `DTMS` | Death | `MUSSpecialDeath` | When the player dies |
| `LUMS` | Level up | `MUSSpecialSuccess` | When the skills menu opens on its level-up page |
| `DCMS` | Dungeon cleared | `MUSDungeonCleared` | With the "cleared" notice |
| `SCMS` | Success | `MUSSpecialSuccess` | Never: the game itself never starts it |

Each plugin's `DOBJ` is merged by tag; the last plugin wins. A special moment plays one track
and does not loop. When the track ends, the music it interrupted comes back. A cell change during
the moment changes only what comes back. Combat has priority 2. So combat does not cut
`MUSSpecialSuccess` short, because its priority 1 is better. `MUSDungeonCleared` has priority 2,
the same as combat, so whichever of the two is already on top keeps playing.

A clean-room read of `SkyrimSE.exe` 1.7.104.0 (2026-11-06, behaviour only) gave these rules:

- The game starts `LUMS` when the level-up menu opens, not when the level is reached.
- No code in the game reads `SCMS`. The success music that plays in quests must come from
  scripts, through `MusicType.Add()`, which OpenSky already runs.
- `DCMS` plays when a location turns cleared and has the `LocTypeClearable` keyword
  (`DOBJ` `KWDO`). A location is cleared when it has at least one boss reference (`LRTB`)
  and every boss reference is done ([cleared locations](cleared-locations.md)).
- `DTMS` plays only if its `MUSC` has the "Plays One Selection" flag.

`MUSSpecialSuccess` has the flags "Plays One Selection", "Abrupt Transition", and "Ducks Current
Track", priority 1, and a ducking of 60 dB. The menu that opens on a skill increase plays the UI
sound `UILevelUp`, not music. In the reference game the level-up music is heard within 1.5 s
after the level-up menu opens, while the menu is still up. The level-up menu pauses the world,
so the music system keeps running while a menu pauses the world.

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

[WARNING] OpenSky picks `LUMS` when the menu opens, but its track starts only after the menu
closes, because the music does not advance while a menu pauses the world.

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

Behaviour described from a clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-11-06. The
reference game agreed on 2026-11-06: after `tmm 0`, the bridge's `marker` line moved the player
to each marker, and its `music` state showed Town for Riverwood, Rorikstead, Ivarstead, and
Dragon Bridge (type 2); Dungeon for Bleak Falls Barrow (7), Mzinchaleft (8), and Embershard
Mine (15); and Generic for the capitals, Fort Greymoor (6), Pinewatch (30), and High Hrothgar
(`.logs/issue-1793-discovery*.txt`, local only).

## Playlists

The winning `MUSC` gives an ordered list of playable tracks.

A `MUST` whose `CNAM` is the palette type has `SNAM` children instead of an `ANAM` file. It is a
nested playlist. Nesting is expanded at most 4 levels deep, with a set of visited records. So a
palette that names itself stops instead of looping.

The Creation Kit wiki "Music Track" page (<https://ck.uesp.net/wiki/Music_Track>) gives the
track types:

| `CNAM` type | What plays |
| --- | --- |
| Single track | Its `ANAM` file |
| Silent track | Silence for its `FLTV` seconds, "periods of silence in between traditional Music Tracks" |
| Palette | Its children, in up to three layers at the same time. At `FLTV` − `DNAM` seconds every playing child fades out over `DNAM`; at `FLTV` the palette ends |

A silent track without a positive `FLTV` has nothing to play and is dropped. So is a single track
whose file name breaks the `music\` path rules. The rest keep their order. A playlist that loses
every track gives silence, but the music state still names the `MUSC`. Whether the file exists is
not checked here, because selection reads no files. A missing file fails later, when it loads.

The wiki says a palette's layers play "simultaneously", and the game does so
([palettes](#palettes)). OpenSky plays a palette's children one after another, each limited to
the palette's duration. When palettes nest, the outermost palette with a duration sets the
limit. The 4-level limit and the visited set are OpenSky's own; the game has neither.

Order:

In the game, without `Cycle Tracks` each pick is random among the tracks whose conditions pass,
and leaves out the track that just played when the type has more than one track. With
`Cycle Tracks` the type uses a play order, shuffled, or in `TNAM` order with `Maintain Track
Order`. The order is built again only when the type is (re)started from the list and the order is
empty. So a cycling type that stays on top goes silent after it has used every eligible track.

OpenSky:

- `Maintain Track Order` (`0x0008`) keeps the `TNAM` order.
- Without it, the order is a fixed shuffle. It is a Fisher-Yates shuffle with SplitMix64,
  seeded by an FNV-1a hash of the interior flag, the three links, and the cell. Swift's `Hasher`
  is not used, because it is seeded per process, so two runs of the same scene would differ.

What happens at the end of a track:

- `Plays One Selection` (`0x0001`): play one track, then silence.
- `Cycle Tracks` (`0x0004`): go through the list and start again at the end.
- Neither flag: repeat the one track while the selection stays the same. In the game, only a
  one-track type repeats its track.

`Ducks Current Track` and `Does Not Queue` both matter in the game
([the game's music list](#the-games-music-list)). OpenSky decodes them but does not use them.

## Finding the shipped file

A music path is the name the record gives, normalized
([path resolution](../formats/music.md#path-resolution)). On the shipped install, that name is not
a file that exists. This is observed, not documented: all 242 distinct `MUST` `ANAM` and `BNAM`
names in `Skyrim.esm` end in `.wav`, but all 269 archive entries under `music\` are `.xwm`.
Vanilla `SNDR` sounds are the other way: they really are `.wav`, and need no rule.

So loading a track tries, in order:

1. the path exactly as written;
2. the same folder and stem with the extension `.xwm`, only if step 1 failed and the written name
   has an extension that is not `.xwm`.

A track missing under both names reports the error from the written path. So a missing file is
reported as missing, not as a wrong extension.

This rule sits where the file loads, not in the path normalizing step. Normalizing is a pure
string change. It cannot tell a name that exists from one that does not, so changing the
extension there would guess for every track, including mod tracks that really are `.wav`. The
playing source is named after the file that loaded, so the music state shows the real file.

## Crossfades

In the game, the new music does not fade in: it starts at full volume. The outgoing type fades
over the larger of its own `WNAM` and 4 s; the new type's `WNAM` is not used. "Abrupt
Transition" has no effect. A track with cue points or a palette delays the new music
([the game's music list](#the-games-music-list)).

OpenSky: a crossfade starts the new source at zero gain, fades the old source to silence and stops it,
and fades the new source up over the same time. Both fades move only with the renderer's frame
time, which is zero while paused. So a crossfade freezes in menu mode instead of skipping ahead.

The new selection sets the duration:

- `MUSC` `WNAM`, in seconds, when present;
- 2 seconds when not;
- zero with `Abrupt Transition` (`0x0002`). Both ends apply at once.

Turning music off with the toggle stops at once instead of fading. A context that resolves to
silence still fades out over 2 seconds.

## The game's music list

A clean-room read of `SkyrimSE.exe` (2026-12-10, behaviour only) gave these rules.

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
  always passes. With more than one child, the child that just played is left out. When a child
  ends, its layer picks again at once. If no child passes, the layer stays silent and tries again
  on each update.
- `FLTV` and `DNAM` belong to the whole palette. On load, `DNAM` is cut down to `FLTV`. Time is
  real clock time from the palette's start, without paused time. At `FLTV` − `DNAM` the palette
  asks every playing child to stop, with a fade of `DNAM` seconds, and starts no new child. At
  `FLTV` it is over. With `FLTV` 0 or missing, it ends almost at once.
- A child palette runs by its own `FLTV` and `DNAM`. A child silent track holds its layer silent
  for its own `FLTV`. A child single track with cue points, when stopped, follows the cue point
  stop, but a stopping palette no longer updates its children, so that stop may never finish.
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
  finale fades in from its start over 3 s; both are INI defaults. Without one, playback jumps to
  the last cue point and plays on. The track is done when the main file stops, so the next type
  can start while the finale still sounds.
- With no cue point after the position, the track plays on to its end.
- A track paused during a cue point stop fades out over 500 ms and is done at once. A stop asked
  while the track is paused fades instead of using cue points.
- A loop (`LNAM`) jumps only while the track plays normally and is on top. Resuming after a pause
  sets the counter back to the full count. Any stop ends the looping at once.

### Combat music

When battle music becomes wanted ([combat strength](combat-strength.md)), the game adds `DOBJ`
`BTMS` (vanilla `MUSCombat`) to the same list, by the same path as scripts. `MUSCombat` has
priority 2, flags `0x24` (Cycle Tracks and Ducks Current Track), ducking 100 dB, and `WNAM` 9. On
top, it ducks the playing track by 100 dB over 1 s and starts at once at full volume. Below a
priority 1 type, it waits in the list. When music is no longer wanted, after the 5 s stop timer,
`BTMS` is removed and its track stops by cue point and finale. A full combat reset removes it the
same way. Loading a save during combat adds it again.

## Lifetime

Music sources have no position. The engine leaves them out of the source budget and the cell
purge. So the director alone stops them.

The director follows the same rules as the sound effects director:

- The wanted selection is kept whether it plays or not. A context that arrives while music is off
  is not lost, and turning music on starts it at once.
- A context change, a forced playlist, and the toggle all take one path, so they cannot drift
  apart.
- The music state comes from the live sources. It cannot claim music that already stopped.

The next track starts from the per-frame tick. The audio engine removes a stream that reached
its end, and the director notices this in the same frame. Sources fading out in a crossfade are
tracked apart, so a fading track that ends is not mistaken for the current one. A repeating
selection asks the engine to loop, so it never reaches this step.

## Failures

Nothing throws to the caller. Each failure gives silence plus a reason in the music state:

- no music data: silence, no error;
- a link that does not resolve: the chain goes on;
- a playlist with no playable track: silence, and the `MUSC` is still named;
- a track whose file does not load: it is skipped for the next one, at most once per track. If
  every track fails, silence, with the last load error;
- the audio engine is not running: the selection is kept and starts when the engine does.

## Settings

Music starts with the game. The Sound setting turns all audio off and on.
