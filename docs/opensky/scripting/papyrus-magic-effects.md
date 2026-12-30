---
type: Subsystem
title: Papyrus magic effect scripts
description: How OpenSky starts and ends the scripts of a magic effect, the events they get, and the
  ActiveMagicEffect natives.
tags: [engine, papyrus, magic]
---

# Papyrus magic effect scripts

A magic effect record (`MGEF`) can carry scripts in its `VMAD` field. Each script extends
`ActiveMagicEffect`. The game makes an instance of each script when the effect starts to act on an
actor, and drops it when the effect ends or falls asleep
([rules](../../skyrim/magic/active-effects.md#script-events-around-sleep)). Sources: the Creation
Kit wiki pages
[ActiveMagicEffect Script](https://ck.uesp.net/wiki/ActiveMagicEffect_Script),
[OnEffectStart](https://ck.uesp.net/wiki/OnEffectStart_-_ActiveMagicEffect),
[OnEffectFinish](https://ck.uesp.net/wiki/OnEffectFinish_-_ActiveMagicEffect), and
[OnMagicEffectApply](https://ck.uesp.net/wiki/OnMagicEffectApply_-_ObjectReference).

## Where the start and the end come from

[Active effects](../magic/active-effects.md) live in the world-state store, one list per actor. Each
effect has a per-actor application number. Every change to the list is a journal entry. Each frame,
the Papyrus bridge reads the active-effect entries since the last frame, like the [item
events](papyrus-world.md#item-events):

- A number in the new list but not in the old one is an effect that was added.
- An effect that acts in the new list but not in the old one has started. It was added awake, or it
  woke.
- An effect that acts in the old list but not in the new one has stopped, by expiry, by a dispel, or
  by falling asleep.

An effect acts when its conditions hold and no stronger peak effect holds it back.

The magic code does not know about scripts. It only writes its own state.

## Events

For an effect that was added, `OnMagicEffectApply(akCaster, akEffect)` goes first to every script on
the target that handles it, also when the effect is asleep. For an effect that started:

1. Each script of the `MGEF` gets a new instance.
2. The instance gets `OnInit`, and then `OnEffectStart(akTarget, akCaster)`.

For an effect that stopped, each instance that served it gets `OnEffectFinish(akTarget, akCaster)`.
Each run has its own instances, so two runs of one effect on one actor get two instances. An
instance retires once its queued events have run.

After a load, an effect that still runs gets its instances back with their saved variables and
state, and with no second `OnInit` or `OnEffectStart`. An effect that is asleep in the save gets none.

Two kinds of effect exist only for their scripts:

- An effect with zero duration is stored and removed in the same step. Its scripts get
  `OnEffectStart` and then `OnEffectFinish`.
- An effect that moves no actor value is stored with one empty value, for its duration. A
  potion that nobody cast has `None` as the caster.

An instance sits on the target actor, so the target's other events, such as `OnHit` and
`OnItemAdded`, reach it too. The game does the same. Effect instances never answer as the actor's
own `ObjectReference` script, and they never pair with a form or alias script as a sibling.

## Natives

| Native | Answer |
| --- | --- |
| `ActiveMagicEffect.GetTargetActor` | The actor the effect runs on |
| `ActiveMagicEffect.GetCasterActor` | The caster, or `None` |
| `ActiveMagicEffect.GetBaseObject` | The `MGEF` |
| `ActiveMagicEffect.Dispel` | Removes this one effect; `OnEffectFinish` follows on the next frame |
| `ActiveMagicEffect.RegisterForAnimationEvent` | As the `Form` version |
| `MagicEffect.GetAssociatedSkill` | The skill name of `MGEF` `DATA` magic skill, or `""` |

The update-timer natives on `ActiveMagicEffect` work as on `Form`
([timers](papyrus-timers.md)).
