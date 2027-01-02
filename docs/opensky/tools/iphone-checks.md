---
type: Tool
title: Checks on an iPhone
description: How to install the iPhone app from a Mac, start the game at a place, send it taps, and read
  back its measurements.
tags: [tools, ios, testing, benchmark]
---

# Checks on an iPhone

An iPhone cannot be reached by `openskycli game`. Launch arguments do the same work, and the app
writes its results into its own folder. `xcrun devicectl list devices` shows the device ID.

Build with `make build-phone ARGS=app`, install the product with `xcrun devicectl device install
app`, and start it with arguments after `--`:

```bash
xcrun devicectl device process launch --terminate-existing --device <id> nl.jjgroenendijk.opensky -- --start title
```

| Argument | Does |
| --- | --- |
| `--start <place>` | starts at `title`, `opening` (a new game), `normal`, or a launcher place |
| `--continue <slot>` | loads a save |
| `--script "<steps>"` | runs steps, each after a number of seconds of play: `20 inventory; 24 tap 0.3 0.5` |
| `--device-report` | writes the Metal features, load times, and every 5 s the memory, frame time, and heat to `device-report.json` |
| `--full-load` | keeps the full load on a hot phone, to compare with and without the steps |
| `--benchmark <preset>`, `--benchmark-request <json>` | runs a [benchmark](benchmark.md) tour |

A step is a game action name, `release <action>`, `tap x y`, `drag x y x y`, or `type <text>`.
Places are shares of the view from the top left. A tap takes the same path as a finger.

Results are under `Library/Application Support/OpenSky` in the app's folder:

```bash
xcrun devicectl device copy from --device <id> --domain-type appDataContainer --domain-identifier nl.jjgroenendijk.opensky --source "Library/Application Support/OpenSky/device-report.json" --destination .logs/device-report.json
```

`xcrun devicectl device capture screenshot` takes a picture. It shows game content, so it stays in
`.logs/`.
