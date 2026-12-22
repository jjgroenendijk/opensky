---
type: Subsystem
title: Papyrus attachment data (VMAD) in OpenSky
description: How OpenSky reads VMAD, binds property values to PEX variables, shares inventory item
  scripts, and counts skipped tails.
tags: [format, plugin, papyrus, vmad, formid]
---

# Papyrus attachment data (VMAD)

The `VMAD` layout and the game's rules are on [the Skyrim page](../../skyrim/formats/vmad.md).

The decoder drops a property with flags 2 only on a placed reference. OpenSky reads the scripts,
turns object values into stable reference keys (see [FormID](../core/formid.md)), and binds the
values to the backing variables named in the [PEX](pex.md) file.

Strings follow the [string decoding](../decisions/string-decoding.md) policy and cannot fail.

OpenSky runs the base scripts of an inventory item on one instance per base form, shared by
every copy of that item, for `OnEquipped`, `OnUnequipped`, `OnContainerChanged`, and `OnRead`.

Every array count is checked against the smallest possible element size before memory is
allocated. A huge count in a short field is an error, not a huge allocation.

If an object value names an alias, does not resolve, or has no world object yet, OpenSky does
not make up an object. The property keeps the default value from the compiled script.

## Fragments

OpenSky reads all five fragment tables. A tail that does not decode to the end of the field is
skipped and counted. Extra bytes after the scripts on any other record type are an error.

A broken `QUST` tail is not fatal. OpenSky counts it, skips the rest, and keeps the main
scripts.

OpenSky refuses an `INFO` tail with an unknown flag bit and keeps the main scripts.

A flag bit outside the listed ones fails a `PERK`, `PACK`, or `SCEN` tail, so it is skipped and
counted.

## Binding values to PEX variables

OpenSky finds a property by name, without case, in the script and then up its parent
scripts. An automatic property binds to the backing variable it names. The value goes to
that exact backing variable name. OpenSky never builds the name itself.

A full property, one with its own `Set` function, binds by running that function once on
the new instance, after the automatic values and before `OnInit`. The setter can write
other variables. Example: the trap trigger base script stores its use limit in a plain
variable that only the `TriggerCount` setter writes. A tripwire that sets `FiniteUse`
needs that limit, or it can never fire. The Creation Kit wiki does not state when the
game runs the setter. Running it before `OnInit` is an inference from this data.

OpenSky reads the name of the backing variable from the PEX file.

A value is converted to a Papyrus value and must pass the declared type check. A property
that is removed, missing, full without a setter, or the wrong type, and an object that does not
resolve, keep the compiled default. OpenSky counts each kind of skip.

## Errors

A cut value, a version outside 2 to 5, an object format other than 1 or 2, a bad string
length, a count that cannot fit, an array before version 5, an unknown property type, or
extra bytes on a record without fragments, is an error.

A `VMAD` larger than 64 KB comes through the `XXXX` size field (see
[ESM container](../core/esm.md)).

The VMAD reader sees the full data and has no 64 KB limit.
