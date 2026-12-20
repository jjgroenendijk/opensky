---
type: Subsystem
title: Quest alias search
description: How OpenSky searches for a Find Matching Reference alias, and where its search stops short of the game's.
tags: [engine, quests, aliases, conditions]
---

# Quest alias search

The game's search is on [the Skyrim page](../../skyrim/quests/alias-search.md).

[Quest state](state.md) says which fill types OpenSky does.

For step 2 OpenSky reads every persistent `REFR` and `ACHR` of the load
order once, at load, because an alias can only hold a persistent reference. The searched part of
that list is built once per session. The matches of both steps go into one list, as in the
game. A persistent reference in the loaded area keeps the answer its live state gave in step 1,
and is listed again in step 2 only when it matched. The references of step 3 are persistent too,
so step 2 already holds them. A candidate outside the loaded area answers from the saved state:
it is disabled as the location lists say, or by its saved enable state,
and dead when the save marks it dead. One with a location ref type also counts as dead once an
actor of its base has died. A miss fails a required alias once every step that applies has run.

A "find matching reference from event" fill also runs the match conditions on the event's
reference, and a reference that fails them does not fill the alias.

Refusing a start because of a gap in OpenSky would present an engine gap as game behaviour.
Only a fill that searched the place the game searches and found nothing fails a required
alias.

The reuse rule refuses the fill, not the start. The page says the rule "is not required for all fill
types" and names one exception, so which types it covers is not documented. Failing the start would
refuse thirteen quests `Skyrim.esm` ships that way.

No quest is blocked from starting.
