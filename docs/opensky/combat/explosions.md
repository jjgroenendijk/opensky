---
type: Subsystem
title: Explosion and debris records in OpenSky
description: How OpenSky detonates explosions and uses the EXPL and DEBR records.
tags: [format, plugin, magic]
---

# Explosion and debris records in OpenSky

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/explosions.md).

## Runtime

The game's own rules are on the
[explosions](../../skyrim/combat/explosions.md) page. The explosion runtime keeps a list of live
explosions and runs each one once a frame:

1. **Creation.** The placed object is made: a `HAZD` spawns a hazard, and a `PROJ` is launched as
   one projectile along the explosion's rotation, with no shooter. A `DEBR` becomes a plain
   reference. The first update runs at once, in the same frame.
2. **Start.** The effect model poser loads the `MODL` model off the main actor and reads the hit
   time and the life from it. When the model is loaded, the sounds, the model, the light, the
   splash, and the fixed image space swap begin. The model is shown for the explosion's life.
3. **Hit.** The impact data set plays as an impact on the ground with no material. Then the `MNAM`
   modifier, the damage, the enchantment, the knockdown, and the destruction damage follow.
4. **Push.** The loose bodies are pushed one update later.

`state destruction` lists the newest explosions. The report of an explosion is made at creation and
is filled in while the explosion runs.

A projectile with the alternate-trigger flag also detonates in the air: when its flight time
reaches the `PROJ` explosion timer, or when an actor other than the shooter comes within the
proximity distance. Such a projectile leaves no stuck arrow.

A spell chooses its explosion once, when it is cast: the payload carries the choice, and the
launch writes it into the projectile's profile with the radius and whether it hurts. An impact of a
projectile therefore sets off only that explosion. A hit without a projectile, such as a spell
with Target Actor delivery, sets off the main effect's explosion on the struck actor.

The actor to blame travels as the origin's cause, or else its shooter. A hazard takes it as its
creator, who casts its spell; another placed object gets it as its actor cause. An enchantment
with no actor behind it is applied with no caster.

Choices and limits:

- The spawn projectile is not used. The game resolves its FormID at load and never reads it
  again, so it changes nothing there either.
- The impact on no material is OpenSky's choice.
- When the model's file is missing or broken, the explosion never starts, as without a model.
- On the install, an `EXPL` placed object is a `HAZD` 4 times, an `ACTI` 11 times, an `EXPL`
  once, and another type 23 times. None is a `DEBR`. Placed objects of other types are
  counted and skipped.

## Debris

A physics debris piece takes its body from its model's collision, at the spawn's size. The body
joins the [loose bodies](../physics/dynamic-bodies.md) of its cell, so it pushes them and actors
meet it. It stands for no reference: no save holds it, no blast or spell pushes it, and it goes
with its piece or its cell. Small debris (layer 19) and actors pass through each other. The piece
fades through the blended pass, as a [sky static](../../skyrim/sky/weather-events.md#sky-statics)
does.
