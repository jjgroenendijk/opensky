---
type: Subsystem
title: Papyrus compiled script (.pex) in OpenSky
description: How OpenSky reads a .pex file - accepted versions, string indices, object sizes,
  unknown opcodes, errors, and script paths.
tags: [format, papyrus, pex, bytecode]
---

# Papyrus compiled script (.pex)

The `.pex` layout is on [the Skyrim page](../../skyrim/formats/pex.md).

OpenSky reads the file into objects, properties, variables, states, functions, and
instructions.

## Version

OpenSky accepts major version 3 with minor version 0 to 2. It rejects newer versions, so that
Fallout 4 fields are never read as Skyrim fields.

Strings follow the [string decoding](../decisions/string-decoding.md) policy, and no string can
fail the file.

## Header

OpenSky checks the magic, the major version, the minor version, and the game ID. It keeps the
compile time, the source file name, the user name, and the machine name.

## String table

OpenSky resolves every index while reading, so the decoded model holds text, not indices.
An index outside the table is an error.

## User flags and objects

OpenSky reads each body inside that size and requires the body to use exactly all of it. This
finds both reading too far and reading too little, before the next object is read at the wrong
offset.

## Objects

OpenSky keeps the value of a variable even when it does not match the declared type. Type
checks belong to the VM.

## Functions

OpenSky does not require a native function to have no body.

## Instructions

OpenSky keeps the argument count as an operand, so the instruction keeps its shape on disk.

An opcode above `0x23` is kept as unknown with no operands. OpenSky cannot know how many
operands to skip. The VM fails if it reaches one.

## Errors

A cut field or object, a wrong magic, a game ID other than 1, an unsupported version, a
string index out of range, an unknown value or debug function kind, a wrong object size,
extra bytes at the end of the file, or an argument count that is not an integer of 0 or
more, is an error.

## Script paths

- A bare `NAME` becomes `scripts\name.pex`.
- `scripts\NAME`, `data\scripts\NAME.pex`, and a leading separator are accepted.
- Separators and case follow the [VFS](../core/vfs.md) rules.
- A name with a `:` is rejected.

`openskycli pex <script>` prints one script from the install by these rules, with each
function's instructions and their operands.

## Not supported

Fallout 4 additions on the same UESP page, such as structs and newer debug data.
