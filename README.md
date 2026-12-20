<p align="center">
  <img src="src/Sources/OpenSky/Resources/Branding/opensky-logo.svg" width="160" alt="OpenSky logo">
</p>

# OpenSky

OpenSky lets you play Skyrim Special Edition natively on a Mac with Apple Silicon. It is a new
game engine, written from scratch. It reads the game files from your own copy of Skyrim and draws
the world with Metal, Apple's graphics system. There is no Windows emulator and no translation
layer.

OpenSky is not made by or connected to Bethesda. It does not include any part of Skyrim. You need
to own the game.

![The OpenSky launcher](docs/images/launcher-play.png)

## Status

OpenSky is an early work in progress. You can load the world and walk around, but many parts of
the game are missing or incomplete, such as quests, magic, and crafting. Expect bugs. You cannot
play the game from start to finish yet.

### Completion progress

The table shows, per area, how many of the things the game data uses OpenSky handles. "Done" means a
program could check it. It does not mean the item behaves exactly like the game. A row with "-" has
no total to count against: it lists failures or names to check. `make rank-gaps` counts this on a
real install and updates the table. The [gap report page](docs/opensky/tools/gaps.md) says what each
area counts.

<!-- gaps:begin -->

Measured on 2026-12-13 by `make rank-gaps`.

| Area | Done | Left | Total | Done % |
| --- | --: | --: | --: | --: |
| Papyrus natives | 508 | 0 | 508 | 100% |
| Papyrus events | 68 | 0 | 68 | 100% |
| Condition functions | 258 | 0 | 258 | 100% |
| Record types | 120 | 0 | 120 | 100% |
| Record fields | 1962 | 72 | 2034 | 96% |
| Record flag bits | 336 | 26 | 362 | 92% |
| Record enum values | 137 | 4 | 141 | 97% |
| Game settings | 1644 | 4 | 1648 | 99% |
| Shallow Papyrus natives | 272 | 0 | 272 | 100% |
| Shallow condition functions | 185 | 0 | 185 | 100% |
| Shallow perk functions | 5 | 0 | 5 | 100% |
| Magic effect archetypes | 37 | 0 | 37 | 100% |
| Perk entry points | 68 | 0 | 68 | 100% |
| Perk entry-point functions | 9 | 0 | 9 | 100% |
| AI package procedures | 30 | 0 | 30 | 100% |
| AI packages that do not resolve | - | 0 | - | - |
| Behavior node classes | 55 | 0 | 55 | 100% |
| Behavior features ignored | - | 139 | - | - |
| Havok classes | 100 | 0 | 100 | 100% |
| Animation events | 145 | 0 | 145 | 100% |
| Behavior graph variables | 696 | 0 | 696 | 100% |
| NIF block types | 145 | 0 | 145 | 100% |
| Lighting shader types | 11 | 0 | 11 | 100% |
| Lighting shader flags | 38 | 0 | 38 | 100% |
| Effect shader flags | 17 | 0 | 17 | 100% |
| Mesh decode failures | - | 0 | - | - |
| Texture variants | 10 | 0 | 10 | 100% |
| Sound file variants | 3 | 0 | 3 | 100% |
| Lip sync data | 1 | 0 | 1 | 100% |
| Menus with no bridge | 23 | 0 | 23 | 100% |
| AS2 runtime | - | 0 | - | - |
| SWF tags | 29 | 0 | 29 | 100% |

<!-- gaps:end -->

## What you need

- A Mac with Apple Silicon (M1 or newer).
- macOS 26 (Tahoe) or newer.
- Skyrim Special Edition, bought and installed, for example through Steam.

## Getting the game files onto your Mac

OpenSky reads the normal Windows install of Skyrim Special Edition. Steam for macOS does not
offer the game, so get the files in one of these ways:

- Copy the whole game folder from a Windows PC where Skyrim Special Edition is installed.
- Download it with SteamCMD, Steam's command-line tool (`brew install --cask steamcmd`):

  ```sh
  steamcmd +@sSteamCmdForcePlatformType windows +login YOUR_STEAM_NAME +app_update 489830 validate +quit
  ```

The game folder holds a `Data` folder with `Skyrim.esm` inside it. OpenSky looks in the
usual Steam folder,
`~/Library/Application Support/Steam/steamapps/common/Skyrim Special Edition/`, and in every
other Steam library folder, such as one on an external drive.

## Installing OpenSky

### Download a preview

1. Download the `.dmg` file from the newest release on the
   [Releases page](https://github.com/jjgroenendijk/opensky/releases).
2. Open the `.dmg` file, and drag OpenSky onto the Applications folder next to it.
3. Open OpenSky. The preview is not notarized (checked by Apple), so macOS stops it the first
   time. Open System Settings, go to Privacy & Security, and press Open Anyway next to the
   message about OpenSky.

### Build it yourself

Building takes some time once.

1. Install Xcode from the Mac App Store, and open it once.
2. Install [Homebrew](https://brew.sh).
3. Open Terminal and run:

   ```sh
   git clone https://github.com/jjgroenendijk/opensky.git
   cd opensky
   make bootstrap
   make install
   ```

`make install` puts `OpenSky.app` in your Applications folder.

## Playing

1. Open OpenSky from your Applications folder.
2. If OpenSky cannot find Skyrim, it opens a folder window. Choose the folder that holds
   `Data/Skyrim.esm`. You can change it later in Settings.
3. Press Play.

The launcher also has pages for graphics settings and for the asset cache. The asset cache
stores game files in a form your Mac can load faster.

OpenSky loads the world on many CPU cores at once. When a part of the world comes into view, it
reads and unpacks the models, textures, and collision shapes of that part side by side, instead
of one after another. Two cores stay free, so the game keeps drawing smoothly while it loads.

## Problems and ideas

Found a bug, or have an idea? Open an issue on
[GitHub](https://github.com/jjgroenendijk/opensky/issues). Say what you did, what happened, and
what you expected.

## License

OpenSky's own code is under the [Apache License 2.0](LICENSE). This covers only OpenSky. Skyrim
and its files belong to Bethesda and are not part of this project.

Developers: start with [AGENTS.md](AGENTS.md) and [docs/](docs/).
