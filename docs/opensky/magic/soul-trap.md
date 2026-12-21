---
type: Subsystem
title: Soul trap
description: How OpenSky fills a gem on a death, and the rules it chose without a source.
tags: [engine, magic, soul-gems, enchanting]
---

# Soul trap

The game's rules are on [the Skyrim page](../../skyrim/magic/soul-trap.md).

Every death reaches the magic session once, from the
same place that raises `OnDying` and `OnDeath`. The session looks for a soul trap effect on the
dying actor and fills a gem its caster carries, the player or an NPC. Only the player's trap shows
the HUD line and counts in the journal. When the player and an NPC both trapped the actor, the
player's trap gets the soul. The death of a caster first ends the traps it cast on resident actors.

OpenSky gives an actor a black soul when
its base record or its race carries `ActorTypeNPC`.

When a white and a black gem are the same size, the
white one is used first, so a black gem is kept for a black soul. That tie rule is OpenSky's.

Any other gem keeps the soul on its own [copy](../items/item-copies.md).
