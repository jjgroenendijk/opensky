---
type: Engine
title: Game data locator
description: How OpenSky finds the user's Skyrim SE install - the search order, what counts as an install,
  and why test hosts ignore saved settings.
tags: [engine, io, config]
---

# Game data locator

OpenSky finds the user's Skyrim SE install when it starts. The install is read-only input. It is
never bundled, cached, or copied.

## Search order

The first source that is set wins. A source that is set but invalid is an error. The search does
not go on to the next source.

1. The `OPENSKY_DATA_ROOT` environment variable. For tests, the CLI, and one-off runs.
2. The `OpenSkyDataRoot` user default. This is the saved setting:
   `defaults write nl.jjgroenendijk.opensky OpenSkyDataRoot "<install path>"`, or the app's
   Settings window.
3. The default Steam path:
   `~/Library/Application Support/Steam/steamapps/common/Skyrim Special Edition`.
4. The same `steamapps/common/Skyrim Special Edition` folder in every Steam library. Steam lists
   its libraries, such as one on an external drive, in
   `~/Library/Application Support/Steam/steamapps/libraryfolders.vdf`. The file is Valve's
   KeyValues text, and each library is one `"path"  "<folder>"` line.

Sources 3 and 4 are searched, not set, so a miss there goes on to the next folder.

The setting lives in one shared defaults domain, `nl.jjgroenendijk.opensky`. The CLI reads it
with `UserDefaults(suiteName:)`. The app uses `.standard`, because its own domain is that
domain and `suiteName` refuses the app's own bundle ID. Both read the same file.

The player's settings, such as volume, key bindings, difficulty, and the graphics options, are not
in this domain. They live in OpenSky's own `Settings.json` file
([player settings](settings.md)). The remaining app settings, such as the time of day and
launch preferences, go through `SettingsStore.shared`, which uses the same domain. A
`SettingKey` names the setting, its type, and the value a missing entry reads as, such as
`SettingKey("TimeOfDaySetting", default: 13.0)`. Code does not call `UserDefaults.standard`:
from the CLI, `.standard` is a different file. Older CLI builds wrote the time of day to the CLI's
own domain, so the CLI moves that value into the shared domain once at start.

The iPhone app uses none of these sources. It searches its own Documents folder
([iPhone app](../decisions/ios-app.md#the-game-files)).

## What counts as an install

A path is an install if `Data/Skyrim.esm` exists under it. A path to the `Data` folder itself is
also accepted, because both forms appear in user settings. `~` is expanded.

The result has the install folder, the data folder, and which source was used. All engine reads
go under the data folder.

## Failure

A failure is a typed error. The app logs it (category `GameData`) and shows how to fix it on the
launcher, whose Play button stays off. Settings stays open to use. There is never a silent fallback.

`saveUserChoice(path:)` checks a path before saving it. An invalid path is an error, and the old
setting stays. `clearUserChoice()` removes the setting.

## Test hosts ignore saved settings

Inside the unit test host, only the environment variable counts. The saved setting, the Steam
path, and the Steam libraries are skipped. The test host is detected by the
`XCTestConfigurationFilePath` variable, as in [testing](../testing.md).

The reason: the test host is the app, and the app reads the app's settings. On a machine where
the app pointed at a real install, unit tests that must not depend on an install read that
install anyway. Clearing the environment variable does not help, because the saved setting is
still there. This once made `make test` hang, opening a real INI file.

Real-data suites check the environment variable, so this does not affect them. UI tests pass a
made-up install through `OPENSKY_DATA_ROOT`.

## plugins.txt

The load order file is found the same way: `OPENSKY_PLUGINS_TXT`, then the `OpenSkyPluginsText`
user default, then the places a macOS install can keep it. A test host skips the saved setting
and the home folder for the same reason. Unlike the install, a missing `plugins.txt` is not an
error. It means the vanilla masters. See [plugins.txt](plugins-txt.md).
