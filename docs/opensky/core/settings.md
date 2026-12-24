---
type: Engine
title: Player settings
description: How the player's settings are stored, where their defaults come from, and which system each one reaches.
tags: [engine, settings, ui, menu]
---

# Player settings

One store owns every player setting at runtime. A write is clamped, saved, and sent to the system
that uses it at once.

## Storage and defaults

- The values live in `~/Library/Application Support/OpenSky/Settings.json`. OpenSky never
  writes the game's INI files. This is permanent: the install is read-only input, so an audio
  slider, which the game stores in the `fVal` keys of `[AudioMenu]`, is stored here too.
- A missing value uses the catalog default. The catalog takes its defaults from the
  install's `Skyrim/SkyrimPrefs.ini`, `Skyrim.ini`, and `SkyrimCustom.ini` where a key has a
  valid value, for example `fAudioMasterVolume`, `iDifficulty`, and `bCrosshairEnabled`
  ([INI](ini.md)).
- `[General] bDisableAllGore=1` turns the gore setting off until the player changes it in
  OpenSky. With it off, hits show no blood, no head is cut, and gory spell effects show no hit
  shader or art.
- `[Interface] fMaxSubtitleDistance` has no row in the settings. It goes from the INI files to
  the subtitles.
- The audio menu's category rows come from the sound categories, with their labels and
  defaults. Their starting values come from the 8 `[AudioMenu]` slots, matched by category
  FormID ([sound records](../audio/sound.md#menu-values-and-audiomenu)). The menu default is
  the category's `UNAM`, and 1.0 for master.
- `fMouseHeadingSensitivity` 0.0125 is the slider middle. OpenSky picked this mapping; the
  game's own curve is not documented.
- The Save on Pause timer reads `bSaveOnPause` and `fAutosaveEveryXMins`.

## Where each value goes

| Setting | Reaches |
| --- | --- |
| Sound | Starts or stops the audio engine |
| Master and category volumes | The audio engine, again after it is rebuilt |
| Look sensitivity, invert Y | The camera input |
| Crosshair, compass, floating markers, HUD opacity | The HUD movie and the SWF layer |
| Difficulty | The combat damage multipliers, from the `fDiffMult*` GMSTs |
| Key bindings | The game view's key table ([control map](../ui/controlmap.md)) |
| Save on rest, wait, travel, pause | The autosave policy |
| Start at title screen | Whether the session opens on the title menu |
| Survival Mode | The Survival Mode plugin's globals. Only the save keeps this value ([Survival Mode prompt](../progression/survival-mode.md)) |

The two subtitle settings choose which lines the HUD shows
([dialogue menu](../ui/dialogue-menu.md), "Subtitles").

## Autosaves

Autosaves rotate over three slots, `Autosave1` to `Autosave3`: an empty slot first,
else the oldest. Quicksave writes the slot `Quicksave`. A pause save waits until the
chosen number of minutes has passed since the last save of any kind.

The HUD shows `sAutoSaving` when an autosave is written and `sQuickLoading` when a quickload
starts. A quickload with no quicksave shows `sSaveNotAvailable` instead.
