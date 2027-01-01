---
type: File Format
title: Papyrus compiled script container (.pex)
description: Big-endian Skyrim SE PEX 3.2 layout - header, string table, objects, functions,
  values, and opcodes - and script path rules.
tags: [format, papyrus, pex, bytecode]
---

# Papyrus compiled script (.pex)

Skyrim SE stores compiled Papyrus scripts as `.pex` files under `scripts\`. The
[Papyrus VM](../scripting/papyrus-vm.md) runs them.

Source:
[UESP, Compiled Script File Format](https://en.uesp.net/wiki/Skyrim_Mod:Compiled_Script_File_Format).
It gives the big-endian byte order, the field sizes, the flags, the value types, and the
opcode table.

## Version

UESP calls the Skyrim layout PEX 3.0, and 3.1 for later updates. Vanilla Skyrim SE files
(base game, DLC, and Creation Club) all have version 3.2 and game ID 1. All 14,302 vanilla
scripts decode with the documented layout.

Every integer and float is big-endian. A string is a big-endian uint16 byte count, then the
bytes. UESP says UTF-8, but a mod's compiler can write anything.

## Header

| Type | Field | Value |
| --- | --- | --- |
| uint32 | Magic | `0xFA57C0DE` |
| uint8 | Major version | 3 |
| uint8 | Minor version | 0 to 2 |
| uint16 | Game ID | 1 (Skyrim) |
| uint64 | Compile time | |
| wstring | Source file name | |
| wstring | User name | |
| wstring | Machine name | |

## String table

A uint16 count, then that many strings. Later fields refer to strings by uint16 index.

## Debug information

One byte says whether debug information follows. If it does: a uint64 modification time
and a uint16 function count. Each function entry has string indices for the object, state,
and function names, a one-byte function kind (0 to 3), a uint16 line count, and that many
uint16 source line numbers.

## User flags and objects

| Type | Field |
| --- | --- |
| uint16 | User flag count |
| repeats | String index and one-byte bit index |
| uint16 | Object count |
| repeats | String index, uint32 object size, object body |

The object size includes its own 4 bytes.

## Objects

An object starts with string indices for its parent class and its documentation, a uint32
user flag mask, and a string index for its automatic state. Three counted lists follow:
variables, properties, and states.

A variable is a name index, a type name index, uint32 user flags, and one value.

A property is name, type, and documentation indices, uint32 user flags, and a one-byte flag
mask:

| Bit | Flag | Data that follows |
| --- | --- | --- |
| 0 | Readable | Getter function, unless automatic |
| 1 | Writable | Setter function, unless automatic |
| 2 | Automatic | Index of the backing variable |

A getter or setter is a function without its own name field. An automatic property has a
backing variable instead of getter and setter.

A state is a name index and a counted list of named functions.

## Functions

| Type | Field |
| --- | --- |
| string index | Return type |
| string index | Documentation |
| uint32 | User flags |
| uint8 | Function flags: bit 0 global, bit 1 native |
| counted (name, type) pairs | Parameters |
| counted (name, type) pairs | Local variables |
| counted instructions | Body |

Native functions normally have no body.

## Values

Each value starts with a one-byte kind:

| Kind | Value | Data |
| --- | --- | --- |
| 0 | null | none |
| 1 | identifier | string index |
| 2 | string | string index |
| 3 | integer | int32 |
| 4 | float | float32 |
| 5 | Boolean | one byte. 0 is false |

## Instructions

The opcode byte sets a fixed number of operands for opcodes `0x00` to `0x23`. They cover:
no-op, integer and float math, comparisons, jumps, assign and cast, calls, return, string
join, properties, and arrays (create, length, get, set, find).

Most opcodes name their result first: `array_getelement` has the result, the array, and the index.
`array_findelement` and `array_rfindelement` name the array first: the array, the result, the value
to find, and the start index.

`callmethod`, `callparent`, and `callstatic` have their fixed operands, then one value that
must be an integer of 0 or more: the argument count. That many argument values follow.

Skyrim opcodes have no length. Vanilla has no opcode above `0x23`.

## Vanilla scripts

| Measure | Value |
| --- | ---: |
| Scripts | 14,302, all decode |
| Functions | 56,474 |
| Instructions | 310,731 |
| Calls to other scripts | 130,349 |
| Unknown opcodes | 0 |

The most common opcodes are `callmethod`, `cast`, `assign`, `jmpf`, `jmp`, `return`,
`cmp_eq`, and `callstatic`. The most called functions are `self.onBeginState`,
`self.onEndState`, `self.GetOwningQuest`, and `game.GetPlayer`. Scripts spell function
names with different case, but Papyrus looks names up without case.
