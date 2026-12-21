---
type: Tool
title: Developer console
description: The developer console window - how to open it, the three kinds of line it runs,
  the classic console commands it knows, and how an agent drives it.
tags: [tool, cli, agent, app-ui]
---

# Developer console

The developer console is a separate window beside the game. It runs one typed line at a time
and prints the result. It does not copy the look of the game's own console: it is a native
macOS window with an output view and one command line.

## Opening it

The "Developer console" switch under "Developer" on the Settings page turns the console key
on. It is the player setting `developer.console`, off by default, and it shows with "Show
details" on. With it on, the console key in the game window shows or hides the window. The key
is the control map's `Console` event, scan code `0x29`: the key left of `1` (`` ` `` on a US
keyboard, `§` or `<` on others).

The game keeps running while the window is open. The window takes the keyboard, so the player
stands still until the game window is clicked again. Use `time pause` for a still world.

`openskycli game console open` shows the window also with the switch off.

## What a line runs

A line is split into words as a shell splits them: quotes keep spaces inside one word, as in
`debug teleport --cell "Riverwood"`. The first words decide where the line goes.

| Line | Runs |
| --- | --- |
| A [game command](game-commands.md), with or without `game` in front | Inside the app, through the same router as the control socket. `state player`, `debug time 13` |
| A classic console command (below) | The `debug` command that does the same |
| `clear`, `history`, `help [command]` | The console itself |
| Anything else, with or without `openskycli` in front | The bundled `openskycli`, as a separate process with the game's data root. `record show IronSword`, `gmst list fJumpHeightMin` |

A game command name wins over a CLI command of the same name: `benchmark` flies the tour in
the open window, and `openskycli benchmark` runs the CLI's own benchmark. A line that starts with
`game` or `openskycli game` always goes to the app. So `game launch`, `game attach`, and
`game run`, which the CLI itself carries out, run only from a terminal.

A line that waits, such as `time step 60` or a CLI run, holds the next lines until it ends.
Esc stops it; on an empty idle line, Esc hides the window.

| Key | Does |
| --- | --- |
| Return | Runs the line |
| Up, Down | Recalls earlier lines |
| Tab | Completes a command name, or lists the matches |
| Esc | Stops the running line, else clears the line, else hides the window |

## Classic console commands

These follow the commands of the game's own console (UESP "Skyrim:Console"). A reference in
front, as in `player.additem` or `0001A675.kill`, names the actor. Without one, the target
under the crosshair takes the place of the console's selected reference.

| Classic | Becomes |
| --- | --- |
| `coc <cell>` | `debug teleport --cell <cell>` |
| `cow <worldspace> <x> <y>` | `debug teleport --worldspace <worldspace> --x <x> --y <y>` |
| `fw <weather>`, `sw <weather>` | `debug weather <weather>` |
| `setstage <quest> <stage>` | `debug quest <quest> <stage>` |
| `set gamehour to <h>` | `debug time <h>` |
| `additem <item> [n]`, `removeitem <item> [n]` | `debug item <item> --count <n>`, negative to remove |
| `setav`, `forceav <value> <v>` | `debug av <value> --value <v>` |
| `modav <value> <d>` | `debug av <value> --mod <d>` |
| `kill`, `resurrect` | `debug kill`, `debug resurrect` |
| `addperk <perk>`, `removeperk <perk>` | `debug perk <perk> on`, `off` |
| `showracemenu` | `debug racemenu` |
| `qqq` | `quit` |

`tgm`, `tcl`, `tfc`, `tm`, `tai`, `tcai`, `lock`, and `unlock` answer that OpenSky has no such
command yet. Any other classic command goes to `openskycli`, which reports it unknown.

## Agent access

`openskycli game console run "<line>"` runs a line exactly as if it were typed in the window,
and replies with `ok` and the printed lines. The line also shows in the window's output and
history, so a person watching sees what the agent ran. `state console` reads the window, the
history, and the output; `console open` and `console close` show and hide the window. The
[game commands](game-commands.md#console) page lists them.
