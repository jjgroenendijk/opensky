---
type: Game Behaviour
title: Papyrus spell natives
description: What Spell.Cast does for each delivery, how spells are equipped, added, and removed by a script, DoCombatSpellApply, HasMagicEffect, the dispel natives, and Preload.
tags: [engine, papyrus, magic]
---

# Papyrus spell natives

## Cast and RemoteCast

`Spell.Cast(akSource, akTarget)` uses a separate "instant" slot of the source. It is not a hand and
not the voice, so a spell that charges in a hand is not touched. It returns nothing.

The call only queues the cast. The game does the cast a little later on its main thread, and the
script waits for that, about one frame. It does not wait for the projectile or for a concentration
spell. Both functions are on the wiki's
[Latent Functions](https://ck.uesp.net/wiki/Category:Latent_Functions) list. What
[`HasMagicEffect` gives right after the call](#directly-after-cast) depends on the delivery.

| Question | Answer |
| --- | --- |
| Is the cost paid at the cast? | No: no magicka, no stamina, and no daily use |
| Does low magicka refuse it? | No |
| Does the skill level change the magnitude? | No |
| Do perks change magnitude and duration? | Yes, those of the caster and the target |
| Dual cast? | Never |
| Skill experience? | Yes for a player caster, when a fire-and-forget effect lands. Not for powers, abilities, or voice spells |
| `OnSpellCast`? | Not sent |

| Refused case | Script log |
| --- | --- |
| No spell | "Cannot cast a None form" |
| No source | "Cannot cast a spell from a None source" |
| An ability, disease, or addiction | "Spell is permanent (e.g. an ability/addiction/disease) and cannot be Cast." |
| A source that cannot cast | "Ref does not have capacity to cast spells." |
| The source's cell is not loaded | "Ref is in an unloaded cell, so it cannot cast spells.", as a warning |

### Each delivery

| Delivery | With a target | Without a target |
| --- | --- | --- |
| Self | Lands on the target actor, not on the source | Lands on the source actor. An activator hits nobody directly |
| Touch | Lands at once on the target, with no range test | The nearest actor within touch reach. For the player, the actor in front |
| Aimed | Fires the projectile | Fires it where the source faces |
| Target actor | Lands at once, with no range or sight test | For an NPC its combat target, for the player the actor under the aim, and for an activator nobody |
| Target location | The target is ignored | For the player the point of the aim ray. For others the source's own casting point, but an effect with a projectile [is refused for an NPC](../magic/spell-delivery.md#an-npc-and-a-target-location) |

Only aimed spells and location spells with a projectile use one. The rest are direct. Example:
`Heal.Cast(PlayerRef, Lydia)` with a self spell heals Lydia, and the player pays nothing.

### How an aimed spell is aimed

- **The player** always shoots along the player's own facing. The target is ignored.
- **An NPC in combat** shoots along its own combat aim, else along its facing. The target is
  ignored.
- **An NPC out of combat** aims at the target's upper body, with lead for its speed.
- **An activator or a trap** aims at the target in the same way. With no target it shoots along its
  own facing.

The shot starts at the magic point of the model. Without one, an actor starts it at 0.7 of its
height, and an activator at its middle.

### Area

An area also works for self, touch, target actor, and target location spells. The centre is the
target, or the source for a self spell. A named target of a self spell gets the effects without an
area, and those with an area only when it stands inside the area around the source. An effect with
an area reaches every loaded actor inside it, at 22 units a foot, neutral ones too. Ghosts and the
caster are left out. A wall blocks it, unless the spell ignores line of sight. An effect without an
area reaches only the direct target.

Two exceptions for a self spell come from its effect with the largest area. With an explosion and an
activator as the source, the centre is the target. When that explosion has the chain flag, the spell
applies no direct area of its own. `RemoteCast` from an activator leaves the blamed actor out.

### Concentration spells

The spell keeps running, and it renews its effect on the target every 0.25 seconds. An actor source
pays its magicka all the time it runs, although the start was free. It ends when:

- the spell's own cast duration is over. A duration of 0 never ends it;
- the caster's magicka falls to 0;
- another `Cast` starts on that source;
- the cast is interrupted, or the caster dies.

For an activator source, only an aimed concentration spell keeps running. Any other kind applies
once.

### Other sources and spells

- A power or a voice spell works like any spell and marks no daily use. A `SHOU` record is not a
  `Spell`, so it cannot be passed.
- `Scroll.Cast` works the same. Afterwards it takes one such scroll from an actor who carries one.
- `RemoteCast` names an actor to blame. That actor counts only when the source is not an actor. It
  then counts as the caster for perks, experience, and the attack.
- A hostile spell still gives `OnHit` and the normal answer to an attack.
- A second `Cast` on the same source ends the first one if it still runs.

## Casting sources

Casting sources are xEdit's `wbCastingSourceEnum`: 0 Left, 1 Right, 2 Voice, 3 Instant. `EquipSpell`
and `UnequipSpell` accept 0 to 2. `GetEquippedSpell` accepts 0 to 3.

## Equipping

`EquipSpell(akSpell, aiSource)` returns nothing and sends the equip event, except for a one-hand
spell with source 2. The actor does not need to be loaded.

| Spell | Result |
| --- | --- |
| A one-hand spell, source 0 or 1 | Goes to that hand, and the old item leaves it |
| A one-hand spell, source 2 | Not selected. See [the voice slot](#the-voice-slot) |
| A two-hand spell | Goes to both hands, whatever the source |
| A power or lesser power | Goes to the voice slot, whatever the source |
| A spell the actor does not know | It is equipped and works, and `HasSpell` stays false, for the player and for an NPC. Nothing is logged. The Creation Kit wiki says instead that the actor is given the spell ([EquipSpell - Actor](https://ck.uesp.net/wiki/EquipSpell_-_Actor)) |

`UnequipSpell(akSpell, aiSource)` does not check that the spell is equipped. It empties the place
where that spell would go. So a wrong hand spell clears whatever spell is in that hand, and a wrong
power clears any power or shout in the voice slot. Example: Flames is in the left hand, and a script
calls `UnequipSpell(Healing, 0)`. The left hand is then empty.

### The voice slot

| Call | A shout is in the slot | A power is in the slot |
| --- | --- | --- |
| `EquipSpell`, one-hand spell, source 2 | The shout stays, and `GetEquippedShout` still gives it. Its unequip event is sent all the same | The power is removed |
| `EquipSpell`, power | The power replaces the shout | The new power replaces the old one |
| `UnequipSpell`, one-hand spell, source 2 | The shout is removed | The power is removed |
| `UnequipSpell`, power | The shout is removed | The power in the slot is removed, also a different one |

### What a slot holds

| Call | Result |
| --- | --- |
| `GetEquippedSpell(0)` or `(1)` | The spell in that hand, or `None` |
| `GetEquippedSpell(2)` with a power | The power |
| `GetEquippedSpell(2)` with a shout | `None` |
| `GetEquippedSpell(3)` | Allowed. No item, menu, or script function equips anything there, so it is normally `None` |
| Any other number | `None`, with "Invalid casting source specified" |
| `GetEquippedShout` with a shout | The shout |
| `GetEquippedShout` with a power | `None` |

Errors in the script log: "Cannot equip a None spell", "Cannot unequip a None spell", and "Casting
source is invalid" for source 3, a higher one, or a negative one. The call then does nothing.

## Knowing a spell

`AddSpell`:

- A new spell is added, and the call returns true. A known one is not added again, and the call
  returns false.
- A known ability, disease, or addiction with no live effect on the actor is applied, and the call
  returns true. An effect is live until something dispels it, also while its conditions fail or while
  it waits to start. One live effect is enough: the call then does nothing and returns false. It also
  returns false when no effect can land.
- A disease that gets a live effect this way sends the `INFC` story event.
- `None` logs "Cannot add a None spell to the actor" and returns false.
- Only the player sees the notice, and only with the verbose argument.

`RemoveSpell` is queued and always returns true:

| Spell | Result |
| --- | --- |
| Added by a script or a book | Removed. It leaves the hands and the voice slot, and its cast is interrupted |
| From the race or the actor's record | Stays. `HasSpell` is still true, and it stays equipped |
| An ability, disease, or addiction from any source | Its active effects end. The two rows above decide if it leaves the list |
| An ordinary spell with running effects | The effects go on |
| An unknown spell | Nothing |

Removing an added greater power also clears its "used today" mark. Example: `RemoveSpell` on a
Nord's frost resistance ends the effect, and `HasSpell` is still true.

`HasSpell` looks at added spells, the actor's record, and the race. A shout counts only from the
actor's record. `None` logs "No Spell or Shout passed to HasSpell", and another kind of form
"Invalid parameter passed to HasSpell". Both return false.

The player and unloaded actors follow the same rules.

`RemoveSpell` with any disease sends the `CURE` story event, also when the actor did not have it.
The ended abilities of a race or a record come back when the body is built the next time
([effects of abilities](../magic/active-effects.md#effects-of-abilities)).

### When the queue runs

`RemoveSpell` and `DispelSpell` queue their work and return at once. The game empties the queue at
the end of the same frame. A script thread gets one such call a frame, so its next line runs in the
next frame:

| Next line in the same thread | Result |
| --- | --- |
| `HasSpell` after `RemoveSpell` of an added spell | False |
| `HasMagicEffect` on a nearby NPC | Most likely still true, and false one frame later |
| `HasMagicEffect` on the player | Most likely false |
| `AddSpell` with the same ability | Applies it again |

Another thread that calls in the frame of the `RemoveSpell` still sees the old state.

## DoCombatSpellApply

`Actor.DoCombatSpellApply(akSpell, akTarget)` returns nothing and logs nothing. It needs no combat,
no range, and no line of sight. No test for a loaded actor is known for a direct target.

- **A disease** lands with a chance of 100 minus the target's `DiseaseResist`, with the resist cut
  to a whole number and to at most 100. With no target, or a target that is no actor, it never
  lands. A target with a live effect of it does not get it again. It does not go into the spell
  list. The player gets the notice "You have contracted ..." and the statistic
  ([diseases](../magic/diseases.md#contracting-it)). Example:
  `wolf.DoCombatSpellApply(DiseaseRockjoint, PlayerRef)` against 25 resist lands in 75 % of the
  calls.
- **An ability or addiction** is put on the target once, with no roll. It is not added to the spell
  list, so `HasSpell` stays false. With no target only a self ability works, on the caller.
- **An ordinary spell** is a checked cast with the caller as caster. It uses the
  [deliveries](#each-delivery) and the aim of `Cast`. A fire-and-forget spell with no charge time
  needs its full cost and pays it, and without enough magicka it fails. A spell with a charge time
  pays nothing here. `OnSpellCast` is sent. The normal magic resistance applies. A hostile spell
  gives `OnHit` and the normal answer to an attack, and no extra crime rule is known.

## HasMagicEffect and the dispel natives

`HasMagicEffect`, `HasMagicEffectWithKeyword`, and the two condition functions use the same test.
They look for the effect in the actor's list of effects and test no state.

| State of the effect | Counts |
| --- | --- |
| Its own conditions fail, so it is inactive | Yes |
| It waits to start | Yes |
| It was dispelled in this frame | Yes, until the actor's next effect update |
| It comes from an ability, a disease, or worn enchanted armour | Yes |
| Its duration has run out | Yes until that actor's next update, then no |
| The conditions on the `MGEF` itself failed at the cast | No. It was never added |
| The actor is not loaded | The list still answers |

`None` returns false, with "HasMagicEffect called with invalid Magic Effect" or
"HasMagicEffectWithKeyword called with invalid Keyword". The `HasMagicEffect` condition gives 0 for
a reference that is not an actor.

### Directly after `Cast`

`Cast` waits until the cast is done, and the cast puts the effects on the target's list at once.

| Cast | `HasMagicEffect` on the target directly after it |
| --- | --- |
| On the caster itself, by touch, or on a target actor without a projectile | True |
| Aimed, with a projectile | False, until the projectile has hit |
| Fully resisted, or the conditions of the `MGEF` fail | False |
| A Reanimate effect | False for the corpse and true for the caster, because the caster's list holds it |

An effect with no duration leaves the list at the actor's next effect update, so true is likely for
it but not sure.

### The dispel natives

- `DispelSpell` ends every effect of exactly that spell, of any type, an ability or a disease too.
  It is [queued](#when-the-queue-runs) and always returns true. The spell itself stays in the
  actor's list.
- `DispelAllSpells` ends the effects of spells, powers, voice spells, scrolls, potions, food,
  poisons, and enchantments that are not constant. It keeps abilities, diseases, addictions, and
  worn enchantments. It marks the effects directly, they end at the actor's next update, and the
  call returns nothing. It stops no caster, so a concentration spell that still runs comes back
  after about 0.25 seconds.

Example: a player has Oakflesh, a Fortify ring, and Ataxia. `DispelAllSpells` ends only Oakflesh.

## Preload

`Spell.Preload` loads the art of a spell early, so a later cast does not stall. It returns without
waiting for the files, and the load runs in the background with low priority.

One effect counts: the one with the highest cost. An aimed spell looks only at effects that have a
projectile. The game loads:

- the model of the effect's hit art. When the effect has a visual effect record, the art of that
  record is used instead;
- its casting art;
- its projectile, when the spell is aimed;
- its explosion, when any effect of the spell has an area;
- the projectile, explosion, and hit art of its dual cast data, with the same two conditions;
- for all effects, the third-person model (`MODL`) of the weapon that the effect gives. The effect
  needs an archetype with an associated item, that item must be a `WEAP` with a model, and flag bit
  18 must be set. In the vanilla masters only the nine Bound Weapon effects fit. The first-person
  model is not loaded. Equipping the spell in a hand loads the same model.

For a disease, ability, or addiction only the hit art is loaded. No sounds are asked for.

The call is counted. Each `Preload` adds 1 when the spell has any art to load, and each `Unload`
takes 1 away. Only the last `Unload` lets the art go, or cancels a load that still runs. An `Unload`
at 0 does nothing. No time limit and no error text are known. Example: two `Preload` calls and one
`Unload` keep the art.

### PrecacheCharGen

`Game.PrecacheCharGen` does the same for the race menu. It works only when the player exists and
nothing is precached yet. It loads:

- every playable head part that is valid for the player's race and sex, with its extra parts: the
  model and its three face-shape files (`.tri`);
- the textures of the player's face tint layers;
- the models of what the player wears, for third and first person, in both the light and the heavy
  body version.

`PrecacheCharGenClear` lets all of it go at once. It is not counted. Example: a change of sex in the
race menu can still load files, because only the present race and sex are precached.
