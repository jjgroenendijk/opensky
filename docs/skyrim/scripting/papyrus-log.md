---
type: Game Behaviour
title: Papyrus script log and user logs
description: The shape of errors and stack traces in the script log, the INI options that turn logging on, and the files of the user logs.
tags: [engine, papyrus, debug]
---

# Papyrus script log and user logs

Two INI options decide what is written: script logging and script tracing. Both are off by default.
The log exists only with logging on. `Debug.Trace`, `Debug.TraceStack`, and `Debug.TraceUser` write
nothing unless both are on.

## Errors

An error in script code is written as `error: TEXT`, then a line with `stack:`, then the stack
lines. An error that a native reports about an object reads `OBJECT: TEXT.`, and its text part is
cut at 79 characters. The errors of the language itself are on
[values and operators](papyrus-values.md).

## Stack traces

`Debug.TraceStack(asTextToPrint, aiSeverity)` writes the text and the call stack, from the innermost
call to the outermost:

```text
warning: TEXT
stack:
    <unknown self>.Debug.TraceStack() - "<native>" Line ?
    [MyScript < (0001A696)>].MyScript.OnActivate() - "MyScript.psc" Line 12
```

- Each stack line starts with a tab. Then come the text of the object, the script name, the function
  name with `()`, the file name in quotes, and the line.
- A global function shows `<unknown self>`. A native shows `"<native>" Line ?`.
- For an inherited function, the script name is the object's own script, and the file name is that
  of the script that holds the function.
- Without line data the line is `Line ?`, and the file name still stands. This is the normal case,
  because the loading of line data is off by default. A function that comes from a save shows the
  text `<savegame>`.
- A long text is cut at 1,023 characters. Then a new line and a tab with `<truncated stack>` follow.
  Without a thread the text is `<empty stack>`.

`aiSeverity` changes only the first word: 0 is `info`, 1 is `warning`, and 2 is `error`. Any other
value logs `Trace error severity is out of range: 5` instead of the text.

`Debug.Trace` writes only the text, with no word in front. Its severity has no visible effect,
except for the same range error.

### The text of an object

| Object | Text |
| --- | --- |
| A form or reference | `[ScriptName <EditorID (0001A696)>]`. The editor ID is usually empty in the game, which gives `[ScriptName < (0001A696)>]` |
| An alias | `alias NAME on quest QUEST (ID)` inside the brackets |
| An active effect | `Active effect N on NAME (ID)` |
| An item in a container | `Item N in container NAME (ID)` |
| A line of dialogue | `topic info ID on quest NAME (ID)` |

## User logs

`Debug.OpenUserLog(asLogName)` opens a named log, `Debug.TraceUser(asLogName, asText, aiSeverity)`
writes to it, and `Debug.CloseUserLog(asLogName)` closes it.

- **Names** hold letters, digits, spaces, and underscores, and ignore case. The empty name passes
  too.
- `OpenUserLog` returns false for a name with another character, and for a log that is already open.
- `TraceUser` returns false when the log is not open.
- `CloseUserLog` with an unknown name does nothing.
- **The file** is `Logs/Script/User/NAME.0.log` in the My Games folder of the game
  ([OpenUserLog - Debug](https://ck.uesp.net/wiki/OpenUserLog_-_Debug)). It is made at the first
  written line, not when the log is opened.
- **Old files.** Four files are kept, `.0` to `.3`. At the opening, `.3` is deleted and the others
  move up by one.
- **The first and last line** are `NAME log opened (PC)` and `Log closed`.
- **The time stamp** starts each line: `[12/22/2026 - 03:04:05PM]` and a space. It gives month, day,
  year, and the local time on a 12-hour clock, with two digits everywhere.
- **The severity** adds nothing to the line.
- **With logging off**, `OpenUserLog` still returns true, but no file is made. `TraceUser` then
  returns true for an open log when tracing is on, and false when tracing is off.
- **The game closes all user logs** when a save loads, when it resets for the main menu or a new
  game, and when a console command reloads the scripts.

The main script log follows the same file rules, as `Logs/Script/Papyrus.0.log`.
