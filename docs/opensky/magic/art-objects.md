---
type: Subsystem
title: Art objects in OpenSky
description: How OpenSky decodes ARTO records and applies hit art and attach techniques.
tags: [format, plugin, records, magic]
---

# Art objects in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/art-objects.md).

OpenSky keeps an unknown art type as its number. A field that is too short is counted as
malformed and the rest of the record still decodes. OpenSky does not read `MODT`; no other field
is left unread.

OpenSky follows the order of the hit shader and the hit-effect art, and turns the hit art to
face the caster. `openskycli game state` names what each effect faces under `facing`.

On the five masters, all 318 ARTO records decode, and every one of the 1,046 non-null ARTO links
resolves in the art-object store.
