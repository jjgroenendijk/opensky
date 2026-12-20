---
type: Subsystem
title: Bounty ledger and stolen goods
description: How OpenSky keeps bounties and crime counts per crime faction, shows stolen goods in the item lists, and saves all of it.
tags: [engine, crime, factions, inventory, runtime-state, save]
---

# Bounty ledger and stolen goods

The game's rules are on [the Skyrim page](../../skyrim/crime/bounty-ledger.md).
This page covers what a [crime](bounty.md) leaves behind: gold owed, a count, and stolen goods.

## The bounty ledger

The crime ledger is a world state component per criminal, with one row per crime faction: the
gold owed and the seven crime counts. It has its own slot, because a bounty changes rarely, while
actor values change sixty times a second.

It is kept per crime faction, not per hold, because this engine has crime factions and not holds.

Rows are sorted by faction, empty rows are dropped, and a repeated faction keeps its last row. So
the same state always saves to the same bytes. A faction the load order no longer has is kept, like
a stored membership or an owned perk. Losing a bounty because a plugin came and went is the
damaging way to fail. The whole component is dropped when it is empty.

### Violent and non-violent gold

The row keeps its gold in two halves. The total still answers "how much is owed".

## Stolen goods

The item lists show one row per item, not per stack, with the stolen count beside it. Two rows
with one name and one FormID would be two identical controls acting on the same items. The
inventory row reads `[stolen]` when the whole row is stolen, and `[n stolen]` when part of it is.

## Saving

Three chunks in the [OpenSky save](../formats/save-actor-chunks.md):

- `CRIM`: one entry per actor with a ledger, one row per faction, with the gold and the seven
  counts.
- `CRVG`: the violent part of each `CRIM` row's gold. `CRIM` still writes the total, so an older
  build loads the right bounty and treats it all as non-violent.
- `STOL`: for each owner with stolen goods, one row per item with its stolen count.

`STOL` sits beside `INVN` instead of extending it. `INVN` entries have no length field, so adding
a flag to each stack would make every older build misread the whole chunk. `INVN` still writes
one row per item with honest and stolen summed. An older build loads a complete inventory that
has only forgotten which copies were stolen. `STOL` is applied after `INVN`, because the split
needs the totals in place first.

A session with no crimes writes none of these chunks.
