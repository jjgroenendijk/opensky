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
choice is the same every run. It remembers the selection it interrupted. When combat ends, it
returns to exactly that selection, without selecting again. So a fight that started in a town ends
with the town's playlist. A cell crossed during the fight changes what combat will return to, but
does not interrupt the fight music. A load order with no combat playlist keeps the current music and
says why. The `MUSCombat` prefix has the same limits as the town prefix. See
[combat](combat.md).

### Scripted music

Scripts add music with `MusicType.Add()` and take it away with `MusicType.Remove()`. The
director keeps these types in a stack. The type with the highest `MUSC` priority (`PNAM`, 1 is
the highest) plays over the cell's music; on a tie the newest one plays. A type without `PNAM`
ranks as 100, the lowest; that default is OpenSky's choice. A cell change only updates what the
stack returns to. Removing the playing type plays the next top, or the cell's music when the
stack is empty. Combat still wins: scripted music waits for the fight to end. The stack is not
saved. An interface sound name that names a `MUSC` adds that type to the same stack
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
the moment changes only what comes back. Combat cuts the moment short and later returns to what
the moment interrupted. During combat, a special moment does not start.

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
| Palette | Its children. Each plays until the palette's `FLTV` seconds are up, then fades out over the palette's `DNAM` |

A silent track without a positive `FLTV` has nothing to play and is dropped. So is a single track
whose file name breaks the `music\` path rules. The rest keep their order. A playlist that loses
every track gives silence, but the music state still names the `MUSC`. Whether the file exists is
not checked here, because selection reads no files. A missing file fails later, when it loads.

The wiki says a palette's layers play "simultaneously". OpenSky plays a palette's children one
after another, each limited to the palette's duration. When palettes nest, the outermost palette
with a duration sets the limit.

Order:

- `Maintain Track Order` (`0x0008`) keeps the `TNAM` order.
- Without it, the order is a fixed shuffle. It is a Fisher-Yates shuffle with SplitMix64,
  seeded by an FNV-1a hash of the interior flag, the three links, and the cell. Swift's `Hasher`
  is not used, because it is seeded per process, so two runs of the same scene would differ.

What happens at the end of a track:

- `Plays One Selection` (`0x0001`): play one track, then silence.
- `Cycle Tracks` (`0x0004`): go through the list and start again at the end.
- Neither flag: repeat the one track while the selection stays the same. That is how a
  single-track `MUSC` behaves.

`Ducks Current Track` and `Does Not Queue` are decoded but not used. They
matter only when two playlists can play at once.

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

A crossfade starts the new source at zero gain, fades the old source to silence and stops it,
and fades the new source up over the same time. Both fades move only with the renderer's frame
time, which is zero while paused. So a crossfade freezes in menu mode instead of skipping ahead.

The new selection sets the duration:

- `MUSC` `WNAM`, in seconds, when present;
- 2 seconds when not;
- zero with `Abrupt Transition` (`0x0002`). Both ends apply at once.

Turning music off with the toggle stops at once instead of fading. A context that resolves to
silence still fades out over 2 seconds.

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
