---
type: Save Format
title: OpenSky save chunks — scripts and quest starts
description: Payload layouts of the PSCR, PTMR, PCAL, PFNC, PTYP, PVAR, PFRG, PQSC, PREG, PLOG,
  SMNS, SMST, QSEV, SPLV, and QJRN chunks in an .osav save.
tags: [format, save, papyrus, quests]
---

# OpenSky save chunks: scripts and quest starts

The container, the key and cell encodings, and the error rules are on [OpenSky save](save.md). The
quest and world chunks are on [save chunks: world](save-world-chunks.md).

## PSCR: script instances

A uint32 instance count, then per instance: the key of the reference the script is attached
to, then:

| type | field | notes |
| --- | --- | --- |
| string | scriptName | lowercase |
| string | activeState | as the script spells it |
| uint8 | firedOnInit | 0 or 1: `OnInit` already sent |
| uint32 | variableCount | variables that follow |

Each variable: string declaring script (lowercase), string name (lowercase), uint8 value
tag, then the value:

| tag | kind | payload |
| --- | --- | --- |
| 0 | none | nothing |
| 1 | boolean | one byte, 0 or 1 |
| 2 | integer | int32 |
| 3 | float | float32 |
| 4 | string | uint16 length + UTF-8 |

Object handles and arrays are written as `none`. The running VM gives them their identity,
and it means nothing after a reload. So a restored script sees its compiled default
([Papyrus VM](../scripting/papyrus-vm.md)). An unknown value tag is `invalidValue`. A float that
is NaN or infinite is read as 0.0, because a mod script can divide by zero. Minimum sizes:
16 bytes per instance, 5 bytes per variable.

## PTMR: update timers

One entry per armed timer slot: the instance's reference key, then:

| type | field | notes |
| --- | --- | --- |
| string | scriptName | lowercase |
| uint8 | slot | 0 real-time repeating, 1 real-time once, 2 game-time repeating, 3 game-time once |
| float64 | interval | the registered interval |
| float64 | remaining | time left when the save was written |

Real-time slots use seconds; game-time slots use game hours. `remaining` is relative to the
save, not an absolute time, so time between saving and loading does not count. The slot
byte is the raw value of `PapyrusUpdateTimerSlot`
([Papyrus VM](../scripting/papyrus-timers.md)). A slot above 3 is `invalidValue`. An
interval or remaining time that is negative or not finite is read as 0.0, so the timer fires
on the next step. Minimum entry size: 26 bytes.

## PCAL: script calls

The Papyrus calls that were running or waiting when the save was written
([script state in a save](../scripting/papyrus-world.md#script-state-in-a-save)). The chunk is
left out when no call waits.

A uint32 array count, then per array: string element type, uint32 value count, the values.
Then a uint32 call count, then per call:

| type | field | notes |
| --- | --- | --- |
| uint8 | flags | bit 0: an owner follows. Bit 1: the call holds its instance. Bit 2: the owner belongs to a magic effect |
| instance | owner | only with bit 0: the instance whose event started the call |
| string | nativeScript | the native function the call waits in |
| string | nativeFunction | |
| string | returnType | the native's return type, as Papyrus spells it |
| wake | wake | what the call waits for |
| return | resume | where the native's answer goes |
| uint32 | frameCount | the frames that follow, bottom of the stack first |

Each frame: string script, uint32 function ordinal, uint32 instruction count, uint8 instance
flag, an instance, a return, uint32 instruction index, uint32 value count, and the values of the
function's slots. The ordinal is the function's place in its script. The instance flag is 0 for no
instance, 1 for an instance, and 2 for an instance of a magic effect.

An instance is a reference key and a string script name. One of a magic effect has the uint64 number
of the effect on that actor after them. A value is a uint8 tag and a payload. Tags 0 to 4 are those
of `PSCR`. The others:

| tag | kind | payload |
| --- | --- | --- |
| 5 | script instance | an instance |
| 6 | reference or form | a reference key |
| 7 | quest alias | the quest's key, uint32 alias ID |
| 8 | array | uint32 index into the chunk's arrays |
| 9 | script instance of a magic effect | an instance with the number of the effect |

Two values with one array index share one array after the load, as before the save.

A return is a uint8 tag: 0 the result of the whole call, 1 thrown away, 2 a value nobody
reads, 3 a variable, followed by its name as a string.

A wake is a uint8 tag and a payload:

| tag | waits for | payload |
| --- | --- | --- |
| 0 | real seconds of world time | float64 seconds left, uint8 answer flag, a value when the flag is 1 |
| 1 | real seconds that also pass in a menu | float64 seconds left |
| 2 | game hours | float64 hours left |
| 3 | the fragments of a quest stage | the quest's key, the value to answer with |
| 4 | the queued start of a quest | the quest's key, uint8: 1 when the stage fragments follow |
| 5 | something the save does not keep | nothing |
| 6 | the walk of a story event | the uint64 number of the event in [`SMST`](save-script-chunks.md#smst-waiting-story-events) |

A time is relative to the save, as in `PTMR`. A time that is negative or not finite is read
as 0.0. An unknown value, return, or wake tag is `invalidValue`. Minimum sizes: 6 bytes per
array, 13 bytes per call, 20 bytes per frame, 1 byte per value.

## PFNC: functions of script calls

The code that the calls of `PCAL` run. So a call goes on in the code it had, also when its script
file changed after the save. A frame with no function here finds it by its ordinal and its
instruction count.

A uint32 function count, then per function: string state, string name, uint8 kind (0 a function, 1 a
getter, 2 a setter), string return type, uint8 flags, the parameters, the local variables, a uint32
instruction count, and per instruction its uint8 opcode, a uint32 operand count, and the operands.
Parameters and local variables are each a uint32 count, and per entry a string name and a string
type. An operand is a uint8 tag and a payload, as in a [compiled
script](../../skyrim/formats/pex.md): 0 nothing, 1 a name, 2 a string, 3 int32, 4 float32, 5 a flag
byte.

Then a uint32 frame count, and per frame of `PCAL`, in its order, the uint32 index of its function.
`0xFFFFFFFF` means none. Then the uint64 number of each call, which the script log shows.

Minimum sizes: 20 bytes per function, 5 per instruction, 4 per name, 1 per operand.

## PTYP: types of script variables

A uint32 script count, then per script: its string name, a uint32 variable count, and per variable a
string name and a string type. A load compares them with the scripts of the install, and the log
names each variable that is gone or has another type
([rules](../../skyrim/scripting/papyrus-log.md#script-data-from-a-save)). Minimum sizes: 6 bytes per
script, 4 per variable.

## PVAR: script variables

`PSCR` keeps numbers, strings, and the state of each script. `PVAR` adds what it cannot hold:

- for a script on an object, each variable that holds an object or an array;
- for a script of a running magic effect, every variable and the state.

One entry per script:

| type | field | notes |
| --- | --- | --- |
| key | target | the object, or the actor under the effect |
| uint8 | hasEffect | 1 when the next field follows |
| uint64 | effect | the effect's `AEFF` number on the actor |
| string | script | |
| string | state | empty for a script on an object |
| uint32 | variableCount | |
| bytes | variables | per variable: declaring script, name, then a value as in [`PCAL`](#pcal-script-calls) |

An array value is an index into the array list of `PCAL`. So an array that two variables hold, or a
variable and a waiting call, is still one array after the load. An object that is not found becomes
`None`. Minimum sizes: 16 bytes per script, 5 per variable.

## PFRG: quest fragments that wait

A quest start and a quest stop
[wait for their stage fragments](../../skyrim/quests/start-and-stop.md). Each fragment has a number,
its ticket. A call waits for the tickets of its own fragments. The chunk is left out when no
fragment waits and no call waits for one.

A uint32 count of marked calls, then per call:

| type | field | notes |
| --- | --- | --- |
| uint32 | index | the call's place in `PCAL`; a mark of a missing call is dropped |
| uint8 | flags | bit 0: the call runs a fragment. Bit 1: it waits for fragments. Bit 2: the fragment's stage is flagged start-up or shut-down |
| uint64 | ticket | only with bit 0 |
| 2 times uint64 | tickets | only with bit 1: the first ticket, and the one after the last |

Then a uint32 count of fragments whose turn has not come yet, and per fragment: the script instance,
the string function name, the uint64 ticket, and a uint8 with bit 2 as above. Minimum sizes: 5 bytes
per call, 14 per fragment.

## PQSC: scripts of quests

One entry per script instance of a quest or of a quest alias. The next start of a stopped quest
[makes these scripts new](../../skyrim/scripting/script-lifetime.md), so a load must know them.

| type | field | notes |
| --- | --- | --- |
| instance | key | the script |
| key | quest | |
| uint8 | flags | bit 0: the script is on an alias. Bit 1: its quest has stopped |
| uint32 | alias | only with bit 0: the alias ID |

An entry whose script does not exist is dropped. Minimum size: 9 bytes per entry.

## PREG: registrations

What scripts registered for, but the update timers in `PTMR`. A uint32 count, then per entry:

| type | field | notes |
| --- | --- | --- |
| key | target | the object of the script, or the actor under the effect |
| uint8 | effect flag | 1 for a script of a magic effect |
| uint64 | effect | only with the flag: the effect's number on the actor |
| string | script | lowercase |
| uint8 | kind | see below |

| kind | what follows |
| --- | --- |
| 0 | sleep: nothing |
| 1 | tracked stats: nothing |
| 2 | line of sight: the viewer key, the target key, a uint8 mode, and a uint8 last state. Mode 0 is both events, 1 a single gain, 2 a single lost. State 0 is not checked yet, 1 not seen, 2 seen |
| 3 | animation event: the sender key and the string event name |
| 4 | update timer of an effect's script: the uint8 slot, and the float64 interval and remaining time, as in `PTMR` |

The line of sight entries come in the order in which their list goes round, from the one that is
next. An entry whose script does not exist is dropped. Minimum size: 11 bytes per entry.

## PLOG: open user logs

The names of the [user logs](../../skyrim/scripting/papyrus-log.md#user-logs) that scripts had open:
a uint32 count, then a string per log. Minimum size: 2 bytes per entry.

## SMNS: story-manager starts per node

One entry per quest the [story manager](../quests/story-manager.md) started: the QUST key, the cell,
a uint32 count, then per node of the story-manager tree its key and a float64 game-seconds time of
the last start. Reset times and "do all before repeating" read them. A time that is not finite is
rejected. Minimum sizes: 12 bytes per entry, 15 per node.

## SMST: waiting story events

What the [story manager](../quests/story-manager.md) keeps for the whole game: the player's key, the
cell, uint8 1 when the start-game pass of the new game is done, and the uint64 number of the newest
event. Then two lists: the events that go first (`AFAV`), and the others. Each is a uint32 count,
and per event its uint64 number and the event as in `QSEV`. A script that waits for an event names
it by that number. At the end, each event of the first list has a uint32 place in the line that it
shares with the script starts. An older save has no places, and they read as 0. Minimum size: 40
bytes per event.

## QSEV: story events of waiting quests

One entry per quest that has a story event and whose start-up has not run yet: the QUST key, then
the event.

| type | field |
| --- | --- |
| uint32 | event code |
| 4 times: uint8, then a key when it is 1 | actor 1, actor 2, location 1, location 2 |
| 4 times: uint32 load-order FormID, 0 for none | created object, form, keyword, quest |
| 2 times: float32 | value 1, value 2 |

An entry for a quest that `QSTS` does not name is dropped. Minimum size: 39 bytes per entry.

## SPLV: difficulty of spawned actors

One entry per spawned actor that a quest alias made with a level setting: its key, then the int32
[level modifier](../../skyrim/formats/quest-records.md). It joins the `SPWN` entry with the same
key. Minimum size: 11 bytes per entry.

## QJRN: journal list

One entry on the player, with the list the journal's rows come from
([journal](../ui/journal.md#runs-of-a-quest)):

1. A uint32 count, then per objective entry, oldest first: the QUST key, a uint32 run, a uint16
   objective index, and the flag byte of a `QSTS` objective.
2. A uint32 count, then per older run: the QUST key, a uint32 run, a uint16 stage, and three lists
   with a uint32 count each. The lists hold the uint16 item indexes of the log entry, the global
   copies, and the stored alias objects, in the shape of `QSTS`. A run without items has no log
   entry.

A save without the chunk lists the present run of each quest, in editor ID order. Minimum sizes: 16
bytes per entry, 14 per objective entry, 25 per run.
