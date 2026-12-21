---
type: Subsystem
title: Shouts and equip slots in OpenSky
description: How OpenSky reads SHOU entries and EQUP parents, and maps an equip slot to the hands
  it fills.
tags: [format, esm, magic, record, equipment]
---

# Shouts and equip slots

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/shouts-equip-slots.md).

## SHOU

OpenSky does not force the count of `SNAM` entries to three.

## EQUP

OpenSky still accepts several `PNAM` subrecords and joins them. A trailing partial FormID is
dropped.

## Equip slot to hands

OpenSky names the leaf slots by editor ID, which a mod's copy of the slot also carries. The
walk over parents works like this:

- A slot with no parents is a leaf. `RightHand` and `LeftHand` fill their hand. Any other
  leaf (`Voice`, `Potion`, or a slot a mod adds) fills no hand. This is correct for shouts
  and potions. A power whose slot is `Voice` goes to the voice slot
  ([powers](spellcasting.md#abilities-and-powers)).
- A slot with "use all parents" set fills the union of its parents' hands. So `BothHands`
  fills both hands, and `Shield` fills the left hand.
- A slot without that flag fills one of its parents.
- The walk stops at depth 8, so a loop that a mod creates ends. Vanilla chains are one link
  deep.

A link that names no EQUP gives "unknown", not "no hands". This keeps a broken link apart
from a slot that takes no hand.
