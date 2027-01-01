---
type: Tool
title: Agent control
description: How openskycli game drives the running app - the control socket, the line
  protocol, deterministic stepping, the shared input path, and a worked session.
tags: [tool, cli, agent, testing]
---

# Agent control

Agent control lets a script or an agent play the running app from a terminal. The app runs a
small server, and `openskycli game ...` sends it one command per call. The workflow for agents
is in the `driving-the-running-game` skill, and [game commands](game-commands.md) lists
every command. This page explains how the parts fit.

## The server

The server runs whenever the app runs, so a game the user started from the launcher or from
`/Applications` can be inspected without a restart. The "Agent control" switch under
"Developer" on the Settings page turns it off; it shows with "Show details" on. It is a player
setting, `developer.agentControl`, on by default, and a change applies at once.

`OPENSKY_AGENT_CONTROL` in the app's environment overrides the setting for one launch: `1` turns
the server on and `0` turns it off. `openskycli game launch` opens the app with `1`, so it works
with the switch off, and with `OPENSKY_SKIP_LAUNCHER=1`. UI test runs set `0`, so they never take
the socket of a game the user has open. App-hosted unit test runs never start the app delegate,
so they open no socket either.

`game launch` also sets `OPENSKY_SURVIVAL_MODE`, from `--survival-mode on|off|ask` with `off` as
the default. So the Survival Mode question never stops an agent session unless the script asks
for it ([Survival Mode prompt](../progression/survival-mode.md)).

It listens on a Unix domain socket, never a network port. The default path is
`~/Library/Application Support/OpenSky/agent-control.sock`; `OPENSKY_AGENT_SOCKET` changes it
for both the app and the CLI. The folder is created with mode 0700 and the socket with mode
0600, so only the user's own processes can connect. A stale socket file from a crashed app is
removed at start; a live one is an error, so two apps never share a path.

The app polls the socket on the main actor from a run-loop timer. Every command therefore
runs between two frames, on the same actor as the game, with no locks.

## Wire format

Newline-delimited JSON. Each line is one object; a line over 128 KiB is refused.

1. On connect, the app sends a hello:
   `{"app":"OpenSky","appVersion":"...","dataRoot":"...","protocolVersion":1,"worldReady":true}`.
   The CLI stops with `versionMismatch` when `protocolVersion` differs from its own.
2. The client sends a request: `{"id":1,"command":"state.player","args":{}}`.
3. A waiting command may send stream lines first: `{"id":1,"event":{...}}`.
4. The reply ends the request:
   `{"id":1,"ok":true,"frame":812,"paused":true,"eventSeq":40,"result":{...}}`, or
   `"ok":false` with `"error":{"code":"notFound","message":"..."}`.

A connection runs one request at a time, in order. Error codes: `malformedRequest`,
`unknownCommand`, `invalidArgument`, `notReady`, `notFound`, `unsupported`, `timeout`,
`versionMismatch`, `notRunning`, `failed`.

The CLI turns words into a request: `game input hold forward --frames 60` becomes
`{"command":"input.hold","args":{"action":"forward","frames":60}}`. Kebab options become
camelCase keys, and positional words that read as numbers or `true`, `false`, `on`, `off`
are typed. A switch is a flag with no value: `--sleep` sets `sleep` to true, and `--no-overlay`
sets `overlay` to false.

`AgentCommandCatalog` lists every command with its positionals and options, so there is one
spelling of each. A new app command adds its entry there; `AgentCommandCatalogTests` checks
the names, the help sentences, and that every key is camel case.

## Any CLI drives any app

The CLI and the app do not have to come from one build. Before it parses the words, the CLI
asks the running app for its own list with the `catalog` command, and parses against that
list. So an older CLI can send a command only a newer app knows, and a newer CLI sees which
commands an older app lacks. An app from before the `catalog` command answers
`unknownCommand`, and the CLI then uses its own list.

A word the list does not hold is never sent and never ignored. The CLI prints the failure
on stdout, in the shape of a reply, and exits with 2:

```json
{"error":{"code":"unknownCommand","message":"unknown game command: state weather; 'openskycli game help' lists the commands the app answers (the running app is OpenSky 0.4.0)"},"ok":false}
```

An unknown option gives `invalidArgument` the same way. The router also refuses an argument
key it does not read, for a request that did not come through the CLI. `openskycli game help`
prints the running app's list, or the CLI's own list when no app runs.

Only `protocolVersion` must match: it changes when the line format itself changes, not when
a command is added.

## The installed CLI

`make install` puts the Release `openskycli` inside the app, at
`/Applications/OpenSky.app/Contents/MacOS/openskycli`, and signs the bundle again. That CLI
finds its app from where it sits, so `game launch` opens that app. A session that only
inspects or drives the game needs no build:

```sh
/Applications/OpenSky.app/Contents/MacOS/openskycli game status
```

Build the app only when the change is in the app's own code.

## Pause and step

Every simulation clock in the renderer reads one wall clock. The app gives the renderer a
`SteppedWallClock`, so freezing that one clock freezes movement, animation, physics, scripts,
and game time together, while the window keeps drawing. A step adds exactly one fixed
interval (1/60 s by default) to the clock in the next drawn frame. So a paused run that sends
the same commands gets the same frame deltas on any machine, however fast it draws.

A key press made while paused is kept until the next step, because a frame with no elapsed
time does not consume one-shot input. A screenshot is a copy of the next frame the window
presents, debug view included, so it shows what the user sees. `--offscreen`, `--size`, and
`--world-only` render a second frame instead, with the simulation paused and the debug view off.
The reply's `source` says which one it is.

A step only advances when a frame runs. A hidden window runs no frame, and a step then ends
in `timeout`. A minimised window runs 20 frames a second and draws none, so steps advance, but a
screenshot fails with "the window presented no frame in 2 s"; `--offscreen` still renders one.

## No-draw steps

`time step <n> --no-draw` runs the queued frames with the full simulation and encodes nothing.
Each display frame runs as many of them as fit in 50 ms, then gives the main actor back, so
other requests, such as `state` reads and `events --until` on a second connection, and finished
cell loads still run between batches. A frame runs exactly what a drawn frame runs before its
encode: the camera, cell streaming, the game clock, the world simulation, weather, animation,
particles, and audio. Only the GPU passes and the drawable are skipped. The window shows the last
drawn frame until the steps end, and then drawing starts again by itself.

So the same commands give the same frame deltas with or without drawing. The timeline in each
reply shows `"drawing": false` while undrawn steps are queued. `time resume` from a second
connection ends them early, and the step then finishes. The display link still calls the
renderer, so a hidden window also stops undrawn steps.

To play the opening ride fast and see where it ends, step a long run without drawing, then read
the quest and take a screenshot:

```sh
openskycli game time step 36000 --no-draw
openskycli game state quest MQ101
openskycli game screenshot
```

## The same input path as the keyboard

`input` commands name logical actions, such as `forward` or `activate`. The keyboard and the
agent both go through one dispatcher: in the world an action reaches the camera input; while a
menu owns input, movement becomes menu navigation and other actions are swallowed. So an
injected press does exactly what the key does. `input select <label>` moves the open menu's
selection with the same up and down events, one row at a time. In a message box it picks the
button, as a click does. `input text <text>` sends
characters the way typed keys do, to the menu that takes text now, such as the race menu's
name row. `input key <key>` sends one keyboard key, not an action: the Controls page's
key wait takes it first, so an agent can rebind a key, and otherwise it fires the action the
key is bound to. `input point` and `input click` take `--x` and `--y` as fractions of the game view,
origin top left, and send the pointer events a real cursor sends. They reach only a menu.

## Events

The app keeps the last 512 events in a ring buffer. Each has a sequence number that only
grows. Cell loads and unloads and activations come from streamer callbacks. Menus, deaths,
quest stages, melee hits, and script faults are found by comparing state between polls, so they
can arrive a few frames after the cause. Error and fault lines from the app's own loggers come
from an in-process buffer that `EngineLogger` fills. Querying the system log store instead kept
one core busy the whole time.

`events --until <kind>` waits for the first event of that kind after the request. A plain
`events` lists the ring.

## Limits

- References are named as `player`, `target` (the crosshair), or a hex FormID of a loaded
  reference. There is no editor-ID index for placed references.
- `debug teleport --pos` stays in the current cell, because interior positions are local to
  their cell. `--x --y` and `--cell` change cells. `--worldspace <editorID>` with `--x --y` or
  `--pos` goes to that worldspace first, such as `--worldspace DLC2SolstheimWorld --x 7 --y 8`.
- `debug teleport --x --y` and `--cell` stand the player where the game's `coc` does: on the
  cell's `COCMarkerHeading`, else on an `XMarkerHeading`, else on an `XMarker`
  ([centre on cell](../world/center-on-cell.md)). An exterior cell without one
  puts the player at the cell centre, on the terrain. Where the cell hides its terrain, as
  city worlds such as `WindhelmWorld` do, the player stands on the top collision surface
  there, which can be a roof.
- `debug teleport --ref` with a loaded reference stays in the current cell. A form ID that is
  not loaded is looked up in the load order. An exterior one loads its worldspace and cell first.
  An interior one enters its cell through a door first.
- `debug teleport --cell` searches the whole load order. An exterior cell loads its own
  worldspace. An interior is entered through one of its doors. Without a marker in the
  interior, the player stays at that door's teleport marker.
- `debug resurrect` clears the death record and refills the actor values; the ragdoll keeps
  its pose until the cell reloads.
- Items can only be added to or removed from the player.

## Worked example

This session pauses, walks one second, and checks a quest stage and an actor value.

```text
$ openskycli game launch
{"dataRoot":"/Volumes/data/steam/steamapps/common/Skyrim Special Edition/Data",...,"worldReady":true}
$ openskycli game time pause
{"eventSeq":3,"frame":420,"id":1,"ok":true,"paused":true,"result":{"frame":420,"paused":true,...}}
$ openskycli game input hold forward --frames 60
{"eventSeq":3,"frame":481,"id":1,"ok":true,"paused":true,"result":{"action":"forward","released":true}}
$ openskycli game debug av Health --value 50 --text
base: 50
before: 100
name: Health
ref: 00000014
value: 50
$ openskycli game debug quest DA16 10 --text
completed: false
id: DA16
running: true
stage: 10
$ openskycli game screenshot
{...,"result":{"height":720,"path":".../logs/game-screenshot/20261003T180000/screenshot.png",...}}
```

The same checks as a replayable script, run with `openskycli game run check.jsonl`:

```text
{"command": "time.pause"}
{"command": "input.hold", "args": {"action": "forward", "frames": 60}}
{"command": "debug.av", "args": {"name": "Health", "value": 50}}
{"command": "state.av", "args": {"ref": "player", "name": "Health"}, "expect": {"value": 50}}
```
