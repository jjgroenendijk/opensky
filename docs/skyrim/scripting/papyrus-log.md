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

- N counts the calls of one chain from 0. 0 is the outermost one, such as the event.
- M is the saved number of the chain, in decimal.
- The empty state leaves its place empty, which gives two dots: `MyScript..OnActivate`.

Only the waiting calls keep their saved copy. A new call that such a copy makes runs the installed
function. It is looked up by name in the present state, then the empty state, and through the parent
scripts. When there is none, the log gets
`error: Method FUNCTION not found on SCRIPT. Aborting call and returning None` with its stack lines,
and the saved copy goes on with `None`.

### A chain that does not come back

When one value of one call cannot be restored, the whole chain of calls is thrown away. The value
can be the object itself, a parameter, a local variable, or a return value. A script that waits for
an answer is in the same chain, so it is gone too. Calls of other chains that waited for the same
object go on. The log gets the line of the [value](#script-data-from-a-save), and then:

```text
error: Failed to read stack frame N in stack M from save
error: Failed to load frame N data for stack M from save game
error: Unable to load stack M from save game
```

Two changes of a function drop the chain too. The first is a function that was native in the save
and is not native now. The second is a value that does not fit the function:

```text
error: Function SCRIPT.STATE.FUNCTION in stack frame N in stack M is native in the save, but non-native in game. Cannot restore function.
warning: Variable V in stack frame N in stack M loaded from save doesn't match compiled type - this function will be prevented from running
```

Only the first value that does not fit gets its line. When the number of values is different, no
value gets one. Then comes the next line, and after it the lines "Failed to load frame" and "Unable
to load stack" from above. In a named state it says `in the "STATE" state`:

```text
warning: Function SCRIPT.FUNCTION in the empty state differs since this save game was made - function will not be resumed
```

### Script data from a save

None of these lines has stack lines. A warning comes once for each script type, not for each object.
`ccqdrsse002_shelterscript` gives no line. An instance whose form is gone is made, with no line.

| Case | Line |
| --- | --- |
| A variable is gone | `warning: Variable NAME on script SCRIPT loaded from save not found within the actual object. This variable will be skipped.` |
| A variable has another type | `warning: Type of variable NAME on script SCRIPT, which is TYPE, doesn't match the type loaded in the actual object. This variable will be skipped.` TYPE is the saved type |
| The same, and the saved type does not exist any more | `warning: Variable NAME on script SCRIPT has an invalid type TYPE loaded from save. This variable will be skipped.` |
| A script type is gone | `warning: Unable to get type SCRIPT referenced by the save game. Objects of this type will not be loaded.` |
| Each instance of that type | `error: Unable to re-create a SCRIPT object attached to`, which ends there. Then `error: Object 0xNUMBER not found on load` |
| Each value of that type | `error: Variable object type SCRIPT is unknown - data will be ignored` |
| A value names an instance that the save does not hold | `error: Object handle 0xNUMBER is missing from the object table - variable value will be cleared` |
| A value names an array that the save does not hold | `error: Array handle 0xNUMBER is missing from the array table - variable value will be cleared` |

NUMBER is the low 32 bits of the saved number of the instance or the array, in capital hex digits
with no zeros in front. It is not a form ID.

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
| An alias whose quest is missing | `alias NAME on <nullptr quest> (ID)` |
| An alias that is missing | `<nullptr alias> (N) on <nullptr quest> (ID)` |
| An effect whose actor is missing | `Active effect N on <nullptr actor> (ID)` |
| An item whose container is missing | `Item N in <nullptr container> (ID)` |
| A line of dialogue with no quest | `topic info ID on <nullptr quest>` |
| A form that is missing | `<nullptr form> (ID)` |
| An object of an unknown kind | `Unknown handle (ID)`, with 16 hex digits |
| No object | `None` |

An ID has 8 hex digits. N is a decimal number. NAME is the editor ID, and it is usually empty for a
container, so two spaces stand there. Each name is cut at 79 characters, and the whole text at 259.

## User logs

`Debug.OpenUserLog(asLogName)` opens a named log, `Debug.TraceUser(asLogName, asText, aiSeverity)`
writes to it, and `Debug.CloseUserLog(asLogName)` closes it.

- **Names** hold letters, digits, spaces, and underscores, and ignore case. The empty name passes
  too.
- `OpenUserLog` returns false for a name with another character, and for a log that is already open.
- `TraceUser` returns false when the log is not open.
- `CloseUserLog` with an unknown name does nothing.
- **The file** is `Logs/Script/User/NAME.0.log` in the My Games folder of the game.
  It is made at the first written line, not when the log is opened.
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
Update budget: 1.200000ms (Extra tasklet budget: 1.200000ms, Load screen budget: 500.000000ms)
Memory page: 128 (min) 512 (max) 153600 (max total)
```

The three budgets have six decimals. The numbers are INI settings of the `[Papyrus]` section:

| Value | Setting | Default | Vanilla files |
| --- | --- | --- | --- |
| Update budget | `fUpdateBudgetMS` | 1.2 | Not set |
| Extra tasklet budget | `fExtraTaskletBudgetMS` | 1.2 | Not set |
| Load screen budget | `fPostLoadUpdateTimeMS` | 2,000 | 500 |
| Smallest memory page | `iMinMemoryPageSize` | 128 | Not set |
| Largest memory page | `iMaxMemoryPageSize` | 512 | Not set |
| Largest total memory | `iMaxAllocatedMemoryBytes` | 153,600 | Not set |

The last line, `Log closed`, comes at a normal exit to the desktop. A load, a new game, and the main
menu do not close the main log.
