---
type: Game Behaviour
title: Papyrus virtual machine
description: The rules of the Papyrus language and VM as the Creation Kit wiki gives them: values,
  truth, states, the per-frame time budget, native call timing, and branch offsets.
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

The truth rules are the documented ones. Zero, the empty string, `None`, and an empty array are
false. A non-zero number, a non-empty string, an object handle, and a non-empty array are true.
Number conversion accepts booleans and numeric strings, including the `0x` integer form.

## Instances

A new instance starts in the automatic state of the first script, from child to parent, that names
one. So a child with an empty automatic state starts in its parent's, as [States
(Papyrus)](https://ck.uesp.net/wiki/States_(Papyrus)) says. The shipped `Tripwire` relies on this:
it names no state, and `TrapTriggerBase` names `Inactive`.

Variables are stored under the script that declared them, so a child and a parent can each own a
private variable with the same name. The shipped `PressurePlate` writes `::Type_var`, which only its
parent `TrapTriggerBase` declares.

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

## The step budget

The game gives all of Papyrus a time budget per frame, `fUpdateBudgetMS` in the `[Papyrus]` section
of `Skyrim.ini`. When the budget is spent, scripts go on in the next frame. The default is 1.2 ms
(Creation Kit wiki, "INI Settings (Papyrus)"). The install's `Skyrim_Default.ini` does not set it,
so the default applies.

## Native timing

In the game, a native call returns after at least one frame. Only the natives in the wiki's
non-delayed category return in the same frame. Latent natives return when their own condition is
met, such as the end of a wait. During any call to another object, the script's instance unlocks, so
another thread can run on it. Sources: [Threading Notes
(Papyrus)](https://ck.uesp.net/wiki/Threading_Notes_(Papyrus)), [Category:Non-delayed Native
Function](https://ck.uesp.net/wiki/Category:Non-delayed_Native_Function), and [Category:Latent
Functions](https://ck.uesp.net/wiki/Category:Latent_Functions).
