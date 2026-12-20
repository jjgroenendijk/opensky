---
type: Subsystem
title: Projectiles (PROJ) in OpenSky
description: How OpenSky reads PROJ DATA - the short struct it accepts, and the light and muzzle
  flash fields it reads.
tags: [format, plugin, records, projectile, archery]
---

# Projectiles

The `PROJ` layout is on [the Skyrim page](../../skyrim/formats/projectiles.md).

OpenSky accepts any `DATA` of 16 bytes or more, because flags through range hold the whole
flight model, and a mod may write a short struct.

OpenSky reads the light, the muzzle flash light, and the muzzle flash duration too
([what a projectile shows](../magic/spell-delivery.md#what-a-projectile-shows)).

UESP calls 0x3C "uint32 always 0"; xEdit calls it `Sound - Disable`. OpenSky follows xEdit.
