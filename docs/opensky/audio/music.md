---
type: Subsystem
title: Music playlists
description: How OpenSky derives the music state, selects and plays a playlist, finds the shipped file,
  crossfades, and reports failures.
tags: [engine, audio, music, playlists]
---

# Music playlists

The game's rules are on [the Skyrim page](../../skyrim/audio/music.md).

The music system turns the [music records](music-records.md) into music that follows the
streamed world. It has two parts, like [world sound effects](world-sfx.md):

- a selection step with no audio device, which picks a playlist from a context;
- a music director on the main actor, which owns the playing sources.

Playback and gain ramps are on the [world audio](audio.md) page.

## Choosing a music type

Cell streaming builds a music key from the center cell and sends it only when it changes. So a
frame with no change costs one comparison. The location is looked up only when the rest of the
key changes, or when the center cell finishes loading. It is sent from the same places as the
ambience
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

Combat does not come from the cell. When combat starts, the director selects the battle music of the
default objects (`DOBJ` `BTMS`, see below). A load order without it falls back to the first `MUSC`
whose editor ID starts with `MUSCombat` (ignoring case), found by FormID so the choice is the same
every run.

So a fight that started in a town ends with the town's playlist. A cell crossed during the fight
changes what combat will return to, but
does not interrupt the fight music. A load order with no combat playlist keeps the current music and
says why. The `MUSCombat` prefix has the same limits as the town prefix. See
[combat](../combat/loop.md).

### Special music

| Tag | OpenSky starts it |
| --- | --- |
| `BTMS` | When combat music starts |
| `DTMS` | When the player dies |
| `LUMS` | When the skills menu opens on its level-up page |
| `DCMS` | With the "cleared" notice |
| `SCMS` | Never: the game itself never starts it |

OpenSky already runs `MusicType.Add()` for scripts.

## Playlists

A palette keeps only the FormIDs of its children. The director looks a child up when it starts, so
nesting has no limit. The game would start a palette that names itself without end. OpenSky never
picks a child that is the palette itself or one of the palettes around it.

A silent track without a positive `FLTV` has nothing to play and is dropped. So is a single track
whose file name breaks the `music\` path rules. The rest keep their order. A playlist that loses
every track gives silence, but the music state still names the `MUSC`. Whether the file exists is
not checked here, because selection reads no files. A missing file fails later, when it loads.

Order:

OpenSky picks by the game's rules, with one SplitMix64 stream for all music. Each new context mixes
an FNV-1a hash of its links and its cell into the stream, so the same walk gives the same picks. The
director keeps the rest of a type's play order, its last track, and the last child of each palette
layer until the session ends. The conditions of a track run with the player as subject, at the moment
of the pick. A track whose file did not load is not picked again.

OpenSky follows `Ducks Current Track` and `Does Not Queue` as the game does
([the game's music list](../../skyrim/audio/music.md#the-games-music-list)).

## Finding the shipped file

A music path is the name the record gives, normalized
([path resolution](music-records.md#path-resolution)). On the shipped install, that name is not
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

OpenSky follows these rules, with cue points, finales, palette clocks, and ducking. The cell's music
sits below every type in the list; where the game puts it is not known. The fades move with the
music's own frame time, which runs on in menus. Turning music off with the toggle stops at once
instead of fading. `openskycli game state music` shows the `ducked` types, the `layers` that sound,
and the `stopping` tracks.

A stream cannot seek. So a loop or a jump to a cue point starts a second source at the new place,
with the gain and the fade of the first, and stops the first. An `.xwm` file starts at the packet that
holds the time, which is at most one packet (about 46 ms) early.

## Lifetime

Music sources have no position. The engine leaves them out of the cell purge. So the director
alone stops them.

The director follows the same rules as the sound effects director:

- The wanted selection is kept whether it plays or not. A context that arrives while music is off
  is not lost, and turning music on starts it at once.
- A context change, a forced playlist, and the toggle all take one path, so they cannot drift
  apart.
- The music state comes from the live sources. It cannot claim music that already stopped.

The next track starts from the per-frame tick. The audio engine removes a stream that reached
its end, and the director notices this in the same frame. Sources fading out in a crossfade are
tracked apart, so a fading track that ends is not mistaken for the current one. A lone
track that nothing can keep from its next pick loops in the engine, without a gap, so it never reaches
this step.

## Failures

Nothing throws to the caller. Each failure gives silence plus a reason in the music state:

- no music data: silence, no error;
- a link that does not resolve: the chain goes on;
- a playlist with no playable track: silence, and the `MUSC` is still named;
- a track whose file does not load: the next pick leaves it out. If
  every track fails, silence, with the last load error;
- the audio engine is not running: the selection is kept and starts when the engine does.

## Settings

Music starts with the game. The Sound setting turns all audio off and on.
