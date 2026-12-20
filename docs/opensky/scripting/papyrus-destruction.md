---
type: Subsystem
title: Papyrus destruction
description: Where OpenSky keeps the destruction state, and how it damages a destructible projectile.
tags: [engine, papyrus, destruction]
---

# Papyrus destruction

The destruction rules are on [the Skyrim page](../../skyrim/scripting/papyrus-destruction.md).

The state lives in the [script state](papyrus-script-state.md), so it is saved, and the conditions
`GetDestroyed` and `GetDestructionStage` read it.

## Projectiles

OpenSky damages a destructible live projectile with each explosion's damage times its falloff
at the projectile's position, as damage that is not forced, from the next update after the blast.
A stage that disables or destroys it removes it first; then each stage passed sets off its
explosion and throws its debris at the projectile's position.
