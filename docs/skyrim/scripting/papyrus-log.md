---
type: Game Behaviour
title: Papyrus script log and user logs
description: The shape of errors and stack traces in the script log, the INI options that turn logging on, and the files of the user logs.
tags: [engine, papyrus, debug]
---

# Papyrus script log and user logs

Two INI options decide what is written: script logging and script tracing. Both are off by default.
An error of the language or of a native needs only logging. `Debug.Trace`, `Debug.TraceStack`, and
`Debug.TraceUser` write nothing unless both are on.

## Errors

An error in script code is written as `error: TEXT`, then a line with `stack:`, then the stack
lines. The errors of the language itself are on [values and operators](papyrus-values.md).

An error that a native reports has the stack lines too. It comes in two kinds, and each native fixes
which one it uses:

| Kind | First line | Example |
| --- | --- | --- |
| About an object | `error: OBJECT: TEXT.`, with the text cut at 79 characters. Without an object, `None` stands in its place | `PlayGamebryoAnimation` |
| Text only | `error: TEXT`, with no added full stop and no cut | `error: Cannot raise 0 to a negative power` |

Global functions use the second kind. So do some member functions, mostly for a None argument, such
as `error: Cannot add a None spell to the actor`. A few natives write `warning:` in place of
`error:`, and a few quest messages write `info:`.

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
  because the loading of line data is off by default.
- Without a thread, or with no function left on it, the one stack line is `<empty stack>`.

`aiSeverity` changes only the first word: 0 is `info`, 1 is `warning`, and 2 is `error`. Any other
value writes `error: Trace error severity is out of range: 5` and the stack lines instead of the
text. A negative value is printed as a large positive one: -1 gives `4294967295`.

`Debug.Trace` writes only the text, with no word in front. Its severity has no visible effect,
except for the same range error.

### Functions from a save

A save holds the functions that waited. At the load, the game compares each one with the installed
script: the return type, the parameters, the native and global marks, the local variables, and a
checksum of the code.

- When all are equal, the installed function goes on, and its stack line is a normal one.
- When something differs, or the installed script has no such function, the saved copy goes on. Its
  stack line has `<savegame>` in place of the file name: `MyScript.OnActivate() - "<savegame>" Line
  ?`.

Both saved-copy cases write a warning at the load, with no stack lines:

```text
warning: Function SCRIPT.STATE.FUNCTION in stack frame N in stack M differs from the in-game resource files - using version from save
warning: Function SCRIPT.STATE.FUNCTION in stack frame N in stack M doesn't exist in the in-game resource files - using version from save
```

### The length limit

An error or a `TraceStack` message holds at most 1,023 characters, without its time stamp. `Trace`
and `TraceUser` have no limit.

- The text is cut first: at 987 characters after `error`, 985 after `warning`, and 988 after `info`.
- A stack line is added only whole, while the message with it has at most 1,004 characters. The
  first line that does not fit ends the list.
- Then comes a line with only a tab, when it still fits, and a line with a tab and
  `<truncated stack>`.

Example: an error with a very long text has 7 characters for `error:` and a space, 987 for the text,
and 7 for the new line and `stack:`. That makes 1,001. No stack line fits, so the two last lines
follow, and the message ends at 1,022.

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
- **Old files.** Four files are kept, `.0` to `.3`. When a new file is made, `.3` is deleted and the
  others move up by one. A log that is closed, opened, and written again makes a new file, so one
  session can use up all four.
- **The first and last line** are `NAME log opened (PC)` and `Log closed`. A log that is opened and
  closed with no line between makes no file and has neither.
- **The time stamp** starts each line: `[12/22/2026 - 03:04:05PM]` and a space. It gives month, day,
  year, and the local time on a 12-hour clock, with two digits everywhere.
- **The severity** adds nothing to the line.
- **With logging off**, `OpenUserLog` still returns true, but no file is made.
- **The game closes all user logs** when a save loads, when it resets for the main menu or a new
  game, and when a console command reloads the scripts.
- **A save holds the names of the open logs.** A load and the console reload open them again, so
  `OpenUserLog` with such a name returns false. The first written line makes a new file.

What `TraceUser` does with a severity from 0 to 2:

| Logging | Tracing | Written | Returns |
| --- | --- | --- | --- |
| On | On | When the log is open | True when the log is open |
| Off | On | No | True when the log is open |
| On or off | Off | No | False |

With another severity it returns false. When both options are on, the range error with its stack
lines goes to the main log, and the user log gets nothing.

## The main log

The main log is `Logs/Script/Papyrus.0.log` and follows the same file rules. With logging on, the
game writes the first message when it starts, before the main menu, so the old files move up once
per start. Each of these lines has a time stamp:

```text
Papyrus log opened (PC)
Update budget: Xms (Extra tasklet budget: Yms, Load screen budget: Zms)
Memory page: A (min) B (max) C (max total)
```

The three budgets have six decimals. The last line, `Log closed`, comes at a normal exit to the
desktop. A load, a new game, and the main menu do not close the main log.
