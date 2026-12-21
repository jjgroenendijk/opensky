---
type: Subsystem
title: Skyrim save change forms in OpenSky
description: How OpenSky decodes and writes change forms.
tags: [format, save, ess]
---

# Skyrim save change forms in OpenSky

The change form layouts are on [the Skyrim page](../../skyrim/formats/ess-change-forms.md).

## Decode status

A decoder reads the documented parts in order. When a flag's data has no documented layout, the
decoder stops there and records why, as `partial(blockedBy:)`. Everything before the stop is kept.
Nothing after it is guessed.

A compressed form inflates only when a decoder asks for it, so listing and histograms stay cheap.

A decoder reads the actor data after the process data only for an actor with no process. Any
other `ACHR` with bytes left there is `partial(blockedBy: "actor process data")`. The decoder
stops at the first set flag of the movement and combat data.

Types with a documented layout are skipped by size. The size tables live beside the reader. A
type with no documented layout stops the extra data list, and the change form becomes partial. Lock
flags are kept but not mapped. The decoder stops at the actor base attributes (flag 0x4).
A leveled creature (type 45) holds an `NPC_` change, which the actor base decoder reads.

Between the attack state and the spell caster mask of the actor data, the decoder skips 14 bytes:
11 flag bytes and the support reference. 22 real saves show this size, and with it the data of an
actor with no process and no movement data ends at its last byte.

A quest with bytes left after the known parts is partial, blocked by `QUEST_SCRIPT` when that
flag is set. OpenSky maps the quest flag bits `0x1` running and `0x2` completed.

## Writing

The writer encodes the parts the decoder reads, and sets each change flag from the fields
that are present. It writes version 74, stores the data uncompressed, and picks the
narrowest length size that holds it. A reference with a part it cannot write, such as an
extra data entry with no documented layout, is refused with a typed error.

- References: a created form's initial data; a move; for an actor, 8 zero bytes for the
  actor header; then form flags, base object, scale, extra data, and inventory.
- Actor base: form flags, faction ranks, the three spell lists, name, race (twice), face,
  and sex.
- Quests: flags, stages, and objectives. Topic infos: only the said-once flag.

[ESS export](ess-export.md) lists what is not confirmed.
