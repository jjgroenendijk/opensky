---
type: Engine
title: FormID and TES4 plugin header in OpenSky
description: How OpenSky reads the TES4 header, numbers FormIDs in the load-order space, and finds the winning record.
tags: [format, plugin, esm, formid, records]
---

# FormID and TES4 plugin header in OpenSky

The header and FormID layouts are on [the Skyrim page](../../skyrim/formats/formid.md).

## TES4 record

OpenSky reads `ONAM` (the overridden forms), `INTV` (raw bytes), and `INCC` (the interior
cell count). It skips fields added by mod tools. Text follows the
[string decoding](../decisions/string-decoding.md) policy. OpenSky never uses the `HEDR` record
count. A FormID with a master index above the number of masters is treated as this plugin, like
xEdit.

## Load-order space

The record stores name a record by (plugin file name, object ID), which does not depend on
load order. The game session works in the load-order space instead, as the console does.
The cell builder, the quest and dialogue stores, and every store built over the whole load
order number their records this way. A store keyed by (plugin, object ID) resolves such a
FormID through the reserved plugin name `<load order>`.

A later plugin's record is decoded inside a decode scope. In the scope, every FormID the
decoder reads moves into the load-order space, and every string-table ID keeps the name of
its plugin. So each field of each record type is translated, such as a reference's base, its
linked references, and its script properties, and no decoder needs its own renumbering.
Outside a scope, a FormID stays as written.

Every engine and CLI path reads plugins as one load order, as the game does. The one entry
point is `ActiveLoadOrder.open(root:)`: it reads `plugins.txt` (or the vanilla fallback), opens
each active plugin, and builds the FormID space.
`tools/lint/load-order-only.sh` fails on a single-file `ESMFile(url:)` outside the format modules.
Assets follow the same rule through the virtual file system, where loose files win over
archives.

The evaluator translates each condition FormID word into the load-order space when it runs.
For identities that must stay stable during a session, see [runtime reference identity](../saves/runtime-state.md).

The load-order space follows the `Game.GetFormFromFile` rule. A light plugin FormID whose object
ID needs more than 12 bits cannot be named in the space and becomes the null FormID. A load
order with no light plugins keeps every plugin on its plain position.

## Record index across plugins

To find the winning version of a record, OpenSky walks the active plugins from lowest to
highest priority. It resolves each FormID through that plugin's master list. A later valid
record replaces an earlier one.

A deleted record, a broken field, or an unreadable group or plugin never removes the last
valid version. When the winning override cannot be decoded, OpenSky falls back to the last
version that can.
