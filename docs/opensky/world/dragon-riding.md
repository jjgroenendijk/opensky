---
type: Subsystem
title: Dragon riding
description: How OpenSky limits Switch Target and the spells a dragon rider may cast.
tags: [engine, actors, riding]
---

# Dragon riding

The game's rules are on [the Skyrim page](../../skyrim/world/dragon-riding.md).

Switch Target steps through the living actors within 60° of the view. The 60° cone is OpenSky's.

OpenSky's rule for a rider's spells follows the UESP list and its note "Area of effect spells or
summons cannot be used". It refuses:

- a spell with target-location delivery, such as a rune;
- a summon, reanimation, bound weapon, hazard, cloak, telekinesis, detect life, guide, or
  invisibility effect;
- a self-delivered hostile effect with an area, such as Fire Storm.
