---
type: Game Behaviour
title: Papyrus virtual machine
description: The rules of the Papyrus language and VM - the kinds of value, instances, branch offsets,
  and states with GotoState.
tags: [engine, papyrus, virtual-machine, bytecode]
---

# Papyrus virtual machine

Language rules come from the Creation Kit wiki: the [Papyrus
category](https://ck.uesp.net/wiki/Category:Papyrus), the [Literals
Reference](https://ck.uesp.net/wiki/Literals_Reference), the [Operator
Reference](https://ck.uesp.net/wiki/Operator_Reference), [Differences from Previous
Scripting](https://ck.uesp.net/wiki/Differences_from_Previous_Scripting), and [States
(Papyrus)](https://ck.uesp.net/wiki/States_(Papyrus)). Instruction shapes and opcode numbers come
from [UESP, Compiled Script File
Format](https://en.uesp.net/wiki/Skyrim_Mod:Compiled_Script_File_Format).

## Values

A value is `None`, `Bool`, a signed 32-bit `Int`, an IEEE-754 binary32 `Float`, `String`, an opaque
object handle, or an array. The declared default is `False`, `0`, `0.0`, the empty string, or `None`
for an object or an array. The `Type[]` spelling is an array type.

Arrays keep their element type and are shared by reference, so a callee that changes an array
changes the caller's array too.

How values are compared, converted, and tested for truth, and what `None`, an array, and a failed
operation do, is on [values and operators](papyrus-values.md).

## Instances

A new instance starts in the automatic state of the first script, from child to parent, that names
one. So a child with an empty automatic state starts in its parent's, as [States
(Papyrus)](https://ck.uesp.net/wiki/States_(Papyrus)) says. The shipped `Tripwire` relies on this:
it names no state, and `TrapTriggerBase` names `Inactive`.

Variables are stored under the script that declared them, so a child and a parent can each own a
private variable with the same name. The shipped `PressurePlate` writes `::Type_var`, which only its
parent `TrapTriggerBase` declares.

When one script declares the same variable twice, the first one wins, with its type and its first
value. The script still loads, and the log gets `SOURCE : error: Duplicate variable "X" in object
"Y"`. A double property gives `Duplicate property`. Only a damaged file stops the load. Example:
`Int X = 1` and then `Int X = 2` gives 1.

Each script on an object is an instance of its own, with its own lock, variables, and state, and
`GotoState` changes only that one. One event starts one call per script, and these calls do not wait
for each other. A call from one script to another script on the same object gives up the caller's
lock and takes the other's, like a call to any other object. A cast to another script finds the
script of that name on the same object, and gives `None` when it is not attached. Two script objects
of the same form are equal when compared.

## Branch offsets

A branch offset is relative to the branch instruction itself, so `jmp 1` goes to the next
instruction. The install confirms it: compiled functions end in `jmp 1` as their last instruction,
which only makes sense as a jump to the end.

## States

Each instance has one active state, compared ignoring case. A function resolves in the wiki's
order:

1. the derived script in the active state;
2. each parent script in the active state;
3. the derived script in the empty state;
4. each parent script in the empty state.

### GotoState

`GotoState` is ordinary script code in the root script. Its steps are:

1. Call `OnEndState`. `GetState` still returns the old state.
2. Store the new name.
3. Call `OnBeginState`. `GetState` returns the new state.
4. The caller goes on. Both events have fully ended by then, waits included.

- **The same state.** There is no check, so both events run again.
- **An unknown state.** This is no error. The name is stored, and `GetState` returns it. Every
  function falls back to the empty state.
- **The empty state.** The steps are the same, with the functions outside any state.
- **`OnEndState` calls `GotoState`.** The inner call starts at once, still in the old state, so the
  same `OnEndState` runs again. With no condition this repeats without end. With a condition that
  stops it, the inner change completes first. Then the outer change stores its own target and runs
  its `OnBeginState`, so the outer target wins.

Example: in state A, `GotoState("B")` runs the `OnEndState` of A, which calls `GotoState("C")` once.
The script passes through C and ends in B.

## Timing

When a native returns, which calls release the lock of an instance, and what the time budget per
frame limits are on [threads and locks](papyrus-threads.md).
