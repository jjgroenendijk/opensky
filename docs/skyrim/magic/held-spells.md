---
type: Game Behaviour
title: Held Spells
description: How long the effect of a concentration spell lives, what makes a renewal the same effect, what each renewal sends again, and when conditions are tested.
---

# Held spells

A concentration spell works for as long as its caster holds it. It does not add a new effect all the
time. Every 0.25 s the spell reaches its targets again, and each hit renews the effect that already
runs there: its elapsed time goes back to 0. A flame spell does the same at each launch of its
[flame](flame-spells.md#effects-on-an-actor).

## When the spell renews

The spell-fire event applies the spell at once. Then a counter runs with the frame time of the
caster. When 0.25 s have passed, the spell is applied once more, and the next 0.25 s start at that
moment.

- What passed over 0.25 s is lost. At 40 ms per frame the interval is 0.28 s.
- One frame gives at most one renewal, a very long frame too.
- An actor's spells come before the effects on it, so a self effect is renewed before it pays.
- With a `SPIT` cast duration above 0, the cast stops when the counter passes it, with no renewal in
  that frame.

A cast that a script orders depends on its source:

| Source | Renewal |
| --- | --- |
| An actor | The call applies the spell, the actor's next update applies it again, and then the rules above hold |
| An object, aimed spell | The projectile launches in the first update after the call, and again at its own relaunch interval |
| An object, any other delivery | None. The call applies the spell once, and the `SPIT` cast duration does nothing |

A `SPIT` cast duration of 0 sets no limit. The cast goes on until something ends it, such as a new
cast from the same source, or an actor that has no magicka left. Vanilla sets a cast duration only
on aimed concentration spells, from 1 to 4 s.

## When the effect ends

The delivery decides this, and the duration of the entry does not.

| Delivery | End |
| --- | --- |
| Self, such as Healing, a ward, Telekinesis, and Grab Actor | With the cast, in the next update of effects. There is no time limit and no taper |
| Target location | With the cast, or when the caster is further from the target than the area of the entry ($`\text{feet} \times 22`$ units). A duration above 0 is a limit too |
| Aimed, target actor, and touch | When the elapsed time reaches the duration plus the `MGEF` taper duration. The end of the cast is not tested |

- For a self spell, each update asks whether the caster still casts this spell with a hand or with
  the voice. So Healing stops when the button is let go, although its duration is 1 s.
- For a self spell with an area, the effect on another actor also ends when that actor is further
  from the caster than the area of the entry ($`\text{feet} \times 22`$ units). Each frame tests
  this.
- An aimed effect with a duration of 0 and no taper lives for one update, and pays
  $`\text{magnitude} \times \text{frame time}`$ in it. The next hit makes a new
  effect. Four vanilla aimed spells and one target actor spell have only a duration of 0.
- A missed renewal has no result of its own. The elapsed time only goes on.

## The same effect

A hit renews a running effect when all of these match:

- the spell
- the caster
- the entry, by its values: the magic effect, magnitude, duration, area, and conditions. A value
  that a flag of the effect turns off counts as 0
- the hand and the source item, for some archetypes only

| The hand and the source item | Archetypes |
| --- | --- |
| Count | Value, Dual Value, Peak Value, Accumulate Magnitude, Absorb, Paralysis, Grab Actor |
| Do not count | Script, Stagger, Cloak, Light, Slow Time, Detect Life, Summon Creature, Telekinesis, Target Value Modifier |

So Flames in both hands give two damage effects, which add up. A script effect of the same spell in
both hands is one effect, and both hands renew it.

A renewal keeps the old magnitude. A new skill level or perk counts only once the effect has ended
and starts again. There is one exception: when the caster changes between a single and a dual cast,
the running effect is multiplied or divided by the dual cast factor, unless it has the Recover flag.

## What each hit sends

| Event | First landing | Renewal |
| --- | --- | --- |
| Script `OnEffectStart` | Yes, when it is awake | No |
| On Hit sound, hit shader, and hit art | Yes, when it is awake | No |
| [Image space modifier](../rendering/image-space.md) of the effect | At the spell-fire event, when the player is the caster | No |
| Pain reaction to a hostile effect without the Painless flag | Yes | No |
| Script `OnMagicEffectApply` | Yes | Yes, also when the conditions then refuse it |
| Script `OnHit` | Yes | Yes, after a renewal that succeeded |
| Reaction of the target to an attack, for a hostile spell | Yes | Yes, after a renewal that succeeded |

`OnHit` is not sent for an effect with the No Hit Event flag, or when the caster and the target have
the same base actor. It needs a caster, and diseases, abilities, and addictions send none.
`OnMagicEffectApply` and `OnHit` are also sent for an effect that lands or is renewed asleep, and
not when it wakes. For an aimed effect with a duration of 0, each hit is a first landing.

The FX Persist flag of the `MGEF` decides how long the sound and the visuals last:

| | With FX Persist | Without it |
| --- | --- | --- |
| On Hit sound | Loops until the effect ends or goes to sleep. A load starts it again | Plays once |
| Hit shader and hit art | Last until the effect ends or goes to sleep, and then fade or play their end | Play through once, and do not follow the effect |

All three start again when a sleeping effect wakes, or when a new effect takes the place of an ended
one. The modifier runs for its own length, and only that of the entry with the highest cost is used.

## Conditions while it is held

The conditions of the `MGEF` record are tested at every renewal. When they fail, that renewal does
nothing, and the running effect goes on: an aimed one to its duration plus its taper, a self one
until the cast ends.

The conditions of the entry in the spell are tested when the effect is added. When they fail, the
effect is added asleep: it does nothing and has not started. After that they are tested each time
the elapsed time passes a full second. So they are not tested again while renewals come more often
than once a second, and an effect that landed asleep stays asleep for that long. An effect whose
conditions fail at such a test goes to sleep: its work ends, its visuals stop, and its clock runs
on. When they pass later, it starts again. What its script gets at each change is on
[active effects](active-effects.md#script-events-around-sleep).
