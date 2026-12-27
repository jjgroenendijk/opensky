---
name: driving-the-running-game
description: Drives the live OpenSky app from the terminal with openskycli game - launch,
  pause and step frames, press or hold input, read player, target, menu, quest and actor
  state, teleport, change actor values or items, wait for events, take screenshots, and
  replay JSONL scripts. Also drives the Windows reference game under Wine with openskycli
  reference - start it, load a save, read its state, run console commands, answer a
  message box, save, and sync the view between both games, and the rules for changing the
  reference tooling under reference/. Use when a task asks to play,
  walk, test, or debug something in the running game window or the reference game, or when
  openskycli game or reference reports notRunning.
---

# Driving the running game

`openskycli game ...` talks to the running app over a local Unix socket. Each call prints
one JSON object, and the reply carries `ok`, `frame`, `paused`, and `result` or `error`.
Ask the CLI first: `openskycli game help` lists every command, and
`openskycli game <command> --help` shows one with its options and values. Both read the
app's own catalog, work without the app, and match the build you drive, so check a command
there before you run it: an unknown option exits 2 instead of being ignored. The same list,
with what each `state` read returns, is in `docs/opensky/tools/game-commands.md`. The protocol is in
`docs/opensky/tools/agent-control.md`. `openskycli reference --help` lists the reference game
commands.

To inspect or drive the game without changing the app's code, build nothing: use the CLI
installed inside the app, `/Applications/OpenSky.app/Contents/MacOS/openskycli game ...`
(`docs/opensky/tools/agent-control.md#the-installed-cli`). Any CLI drives any app, because the CLI
reads the commands from the running app.

When the change is in the app's code, build with `make build-app CONFIG=Release` and
`make build-cli CONFIG=Release` (background shell, root `AGENTS.md`) and launch with `--app`:
in Debug a cell load can take minutes, longer than the 120 s a teleport waits.
Both land in the main checkout's `.cache/Build/<checkout folder>/Build/Products/Release/`
(`docs/opensky/tools/build-system.md`, Build trees): pass `OpenSky.app` there to `--app`, and run the
`openskycli` beside it.

To only look at an asset, an NPC, or a cell, do not launch the game:
`openskycli preview --record <id> --angles all` renders it offscreen and writes a PNG and a
JSON report per angle (`docs/opensky/tools/preview-render.md`). Launch the game when the question
needs time, input, or game state.

## Workflow

1. Set `OPENSKY_AGENT_SOCKET` to a short path of your own, such as
   `/tmp/opensky-<issue>.sock`, on every `game` call. The default socket reaches the user's
   own game or another session's app. A path over 103 bytes, such as one in the scratchpad,
   gives the app no socket.
2. Tell the user a game window will open, then start it with the real data root:
   `openskycli game launch`. It waits until the world is loaded. The app opens a real window
   on the user's screen; a placeholder data root adds a "data not found" alert to it.
3. Mute it at once with `game debug sound off`, and again after the first `cell.loaded`,
   because the user works beside it. To start a new game from the title menu, select `NEW`,
   press Enter, wait until `state menu` shows `titleState` exactly `MainConfirm`, and press
   Enter again. An Enter during `MainConfirmStartAnim` is dropped.
4. Let the game run. Do not pause it with `game time pause`, and never while a new game or
   a cell loads, because a paused game also stops loading: the world never finishes and
   every wait times out. `game time step` pauses first and stays paused, so send
   `game time resume` after it. Each reply's `paused` field shows the state; resume at once
   when it is true and you did not mean it.
5. Act in frames or seconds, not in shell sleeps: `game input hold forward --seconds 1`
   holds forward for one second of game time. To let a long stretch play out, such as the
   opening ride, run `game time step 18000 --no-draw`: it runs five minutes of game time
   without drawing, faster than real time, then draws again
   (`docs/opensky/tools/agent-control.md#no-draw-steps`). Resume after it.
6. Wait for game events instead of guessing a delay:
   `game events --until cell.loaded --timeout 30`.
7. Check with state reads: `game state player`, `state target`, `state menu`,
   `state quest <id>`, `state av <name>`.
8. Look with `game screenshot`. It writes to `.logs/game-screenshot/<UTC>/` by default.
9. End with `game quit` in the same command batch as the checks, and confirm with `pgrep`
   that the app is gone. Close it before any step that does not drive it, such as an edit,
   a build, or a test, even when another capture follows soon: a running game slows the whole
   machine, and a new launch costs less. A clean-room read never waits for this.

For a check that must repeat, write a JSONL script with `expect` objects and run it with
`game run <file>`; it stops at the first failed line. `--record <file>` on any call
appends that call to a script, so record a run first to see the exact `args` keys. Keep
scripts in `.logs/`: they need the user's install, so no tracked suite runs them. A sequence
you run again and again, such as launch, new game, wait, and capture, becomes an `openskycli`
command (`developing-cli-commands` skill), not a shell script in the scratchpad.

To see the launcher or other AppKit UI, capture only the app's window:
`screencapture -x -o -l <windowID>`, with the window ID from `CGWindowListCopyWindowInfo` for
the app's process. Never take a full-screen capture: it shows the user's other windows.

## When it fails

- `notRunning`: no app serves the socket. Start one with `game launch`. An app the user
  opened serves the default socket unless its Settings "Agent control" switch is off or
  it was started with `OPENSKY_AGENT_CONTROL=0`. There is no network port.
- `unknownCommand` or `invalidArgument` on stdout, exit 2: the running app does not know
  that command or option. `game help` lists what it knows. Nothing was sent.
- `versionMismatch`: the line format changed between the two builds. Use the CLI inside
  the app you drive.
- `notReady`: the world is still loading or a door is opening. Wait with
  `events --until cell.loaded`, then retry.
- `timeout` on `time step`: the window is hidden or minimized, so no frame draws. Ask
  the user to keep it visible.

## The Windows reference game

The real Skyrim SE runs under Wine beside OpenSky, to compare behaviour and views
(`docs/opensky/tools/reference-game.md`). The `OpenSkyBridge` SKSE plugin inside it runs console
lines and reports the player's state, so never type keys into its window: Wine drops and
misroutes them. `openskycli reference status` says what the prefix still lacks;
`make build-bridge` installs the plugin once per prefix.

1. Start it with `make run-cli ARGS='reference launch'`, which uses the game's Low preset so both
   games fit on one GPU. Wait for `reference state` to report `"mainMenu" : true`.
2. `reference load [<save>]` loads a save from the main menu, by default the newest;
   `reference newgame` starts the opening ride instead.
3. Read with `reference state`: place, angles, hour, weather, field of view. Its angles are
   the console's: positive pitch looks down, heading 0 is north and turns clockwise.
4. Act with `reference send '<console line>'...`, one line per argument. It returns once the
   game ran them. `send 'save <name>'` saves into the prefix.
5. A message box holds the game until a button is pressed. `state` then lists it under
   `dialog`; press one with `reference answer <index or text>`. Old saves ask about
   Survival Mode after loading; answer `No` to keep a vanilla reference.
6. `reference sync` puts the Windows game at OpenSky's view; `reference follow` puts OpenSky
   at the Windows game's view. Both need the running OpenSky app.
7. Compare both games at 1280 x 720, so pixel counts and crops line up. `reference launch`,
   `reference shot`, and `reference capture` use that size by default; give OpenSky's
   `game screenshot` `--size 1280x720`. A Retina window holds twice the pixels.
8. Close both games when the check is done, because two games slow the machine:
   `game quit`, then `reference send qqq`. `qqq` leaves Windows Steam running, so also run
   the prefix's `steam.exe -shutdown`, then `wineserver -k` with `WINEPREFIX` set, and check
   that no `steam` or `wine` process is left.

To change the files under `reference/`, such as the prefix setup or the `bridge/` plugin,
read [reference-tooling.md](reference-tooling.md) first.

If `reference` reports that the bridge is not running while the game is up, the game has not written
its state for 3 s. A cell load stops it for a few seconds; wait and retry. A longer stall while
another app is in front means the game paused, because `Skyrim.ini` lacks `bAlwaysActive=1`;
`make run-cli ARGS='reference launch'` writes it, so restart the game that way.
