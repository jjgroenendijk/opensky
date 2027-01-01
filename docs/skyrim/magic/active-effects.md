---
type: Game Behaviour
title: Magic and active effects
description: How a magic effect acts on an actor in the game: where the rules come from, the two timed
  behaviors the Recover flag chooses, the expiry floor, condition gating, stacking,
  tapering, hit notices, and drinking a potion or eating an ingredient.
tags: [engine, magic, effects, actors, alchemy]
---

# Magic and active effects

An active effect is a decoded [`MGEF`](../formats/magic-records.md), with the `EFIT` numbers beside
it, acting on an actor. It moves that actor's [actor values](../progression/actor-values.md) and
ends by itself, except when it comes from a disease, an ability, or an addiction. This page covers
effects once they are applied.

Related pages:

- [Spellcasting](spellcasting.md): knowing spells, readying them, and casting.
- [Spell delivery](spell-delivery.md): spells that leave the caster, and resistances.
- [AI spell use](../ai/ai-spell-use.md): NPCs casting in a fight.
- [Item enchantments](item-enchantments.md): weapon charge and worn effects.
- [Enchanting](../items/enchanting.md): disenchanting and making enchantments.
- [Shouts](shouts.md): words of power, dragon souls, and the shout key.

## Sources

Nothing here is from memory. The rules come from:

- The Creation Kit wiki's Magic Effect page, for the flags and the archetype table
  (<https://ck.uesp.net/wiki/Magic_Effect>). The live site refuses automated requests, so it is read
  through the Wayback Machine (environment).
- UESP's Mod File Format/MGEF page, for the `DATA` layout and the flag bits
  (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/MGEF>).
- UESP's Alchemy Effects page, for the ingredient rule
  (<https://en.uesp.net/wiki/Skyrim:Alchemy_Effects>).

Where a source is unsure, that is written down, not guessed.

## The two timed behaviors

The Recover flag decides how a timed effect works. The Creation Kit page says:

> Recover: When this Effect expires, the attribute returns to its previous state. If checked,
> Value Modifier and Peak Value Modifier archetypes will modify their actor value once at the
> start, then modify it back once the Effect expires; if unchecked, the actor value will get
> modified every second and will not be reset at the end. Note that for Magicka and Health, this
> works as follows: If checked, the Maximum and Current values are changed (buff/debuff). If
> unchecked, only current value is affected (heal/damage).

So a timed effect has one of two modes:

- Modifier (Recover set): the magnitude is added to the value's temporary modifier slot when the
  effect starts, and taken away when it ends or is dispelled.
- Per second (Recover clear): each frame pays $`\text{magnitude} \times \text{frame time}`$ into the
  value, and it is never taken back. A ten-second effect of magnitude two pays twenty points: about
  two in the first second, spread over its frames.

An effect with a duration of 0 pays its full magnitude once at the start. It ends in the same frame
when it has no taper, so a restore health potion never appears in the active effect list. With a
taper it stays for that time. One group is different: an effect with a duration of 0 from a
concentration spell, a disease, an ability, or a constant item effect pays per frame, for as long as
it runs, and nothing at the start.

One frame does four things, in this order:

1. A new effect starts. It pays a one-time magnitude here.
2. The frame time is added to the elapsed time.
3. The effect pays for this frame.
4. The effect ends when its elapsed time has reached the duration plus the taper duration.

In the last frame the frame time is cut to the time left. So without a taper the total is exactly
$`\text{magnitude} \times \text{duration}`$: a poison of 3 for 10 s takes 30. An effect whose
duration and taper are both 0 gets no cut.

The same step works for potions, poisons, hazards, weapon enchantments, and spells, and for these
archetypes:

- Dual Value pays the second value the same amount times the second value weight, in the same frame.
- Absorb takes the amount from the target and gives the caster the same amount. When it pays over
  time, the caster gets the full amount even when the target had less left.
- Value and Parts gives each of the seven body part condition values 0.1 of the payment. With a
  second value, that value gets the full payment and the main value 0.1 of it.

One-time damage to a value other than Health is cut to what the target has left, and the cut number
becomes the magnitude of the effect. For example, a hit of 40 on a target with 10 Magicka takes 10,
and its taper starts from 10. An effect whose entry has conditions is not cut. An effect of a
disease, an ability, or an addiction is stored and stays, whatever its duration says. The direction
comes from the Detrimental flag: "This Effect is applied as a negative value (damage) to the
specified Actor Value". A detrimental effect damages the value, and any other restores it.

The No Magnitude flag makes the magnitude of a running effect 0, and the No Duration flag makes its
duration 0. Either of the two also turns the taper off.

## Which archetypes run

Value Modifier, Dual Value Modifier, and Peak Value Modifier move actor values as this page
describes. Every other archetype is on the [archetypes](archetypes.md) page.

| Archetype | Quoted behavior |
| --- | --- |
| Value Modifier (0) | "Modifies the Actor Value by `<MAG>`." |
| Dual Value Modifier (5) | "The first value is modified by `<MAG>`, the second value is modified by `<MAG>` * AV Weight." |
| Peak Value Modifier (34) | "1: The value to modify. 2: A keyword for effects it does not stack with." |

Instant restore and damage are not separate archetypes. Both are Value Modifier entries with zero
duration, which is what vanilla Restore Health and Damage Health are. A record that names no actor
value in the vanilla table (usually -1, "none") applies nothing .

A timed Recover effect on health, magicka, or stamina changes both the maximum and the current
value, as the Creation Kit says. It holds its magnitude in the temporary slot ([actor value
store](../progression/actor-value-store.md)). The maximum rises, the current value rises with it,
and damage taken in the meantime is kept: 125 maximum with 60 taken reads 40 of 100 once the effect
ends.

## The expiry floor

UESP's [Fortify Health](https://en.uesp.net/wiki/Skyrim:Fortify_Health) page: "When the effect
expires, the target loses <mag> points of health unless that would reduce the target's health to 0
or less (the target is left with at least 1 health point when the effect expires)." So an ending
effect leaves a living actor at 1 at least, and a timer never kills. An actor already at zero stays
at zero: the floor protects the living and does not revive the dead. A worn Fortify Health
enchantment coming off takes the same path.

## Conditions

Two lists decide about an effect: the one of the `MGEF` and the one of its entry in the spell or
item. Both are asked about the receiver, an actor or an object
([condition evaluation](../scripting/conditions.md)). An empty list is true.

- The subject is the receiver. The target is the caster.
- For a potion, a meal, an ability, a disease, or a worn enchantment, the target is the actor itself.
  For a weapon enchantment or a poison it is the attacker. For a cloak it is the wearer, and for a
  hazard the actor that made it.
- There is no target without an actor as the caster: a trap, a spell that a script casts from an
  object, a hazard placed in the editor, or an explosion without an owner.
- Later checks use the same two. A dead caster still counts. One that is gone from memory is nobody.
- Reanimate asks its entry list with the caster as both. Its `MGEF` list has the corpse as subject.
- Grab Actor asks only the `MGEF` list, once, with the grabbed actor as subject.
- The lists know no quest, story event, or package.

The `MGEF` list is checked first, when the effect would land. It decides whether the receiver gets
the effect at all. A running effect that is renewed is asked again. The entry list decides when the
effect acts.

Before a cast, only the `MGEF` list is read, and only in two places: an NPC that picks a spell asks
it for the effect it picks the spell for, with itself as the target, and a kill camera asks it about
the foe and the player. Menus never check conditions, so the magic menu describes every effect.

So a failing `MGEF` list means the effect is never stored. A stored effect has its entry list
checked again each time its elapsed time passes a full second. When the check fails, the effect is
suspended: it gives back its share of the modifier slot, and its clock pays nothing. When the check
passes again, it takes its share back. One update makes one check at most, also when several seconds
pass in it. Two updates check at once: the one that adds the effect, and the one without frame time
that follows a weapon hit, a drink, or a meal. A constant effect whose entry list fails at first is
stored suspended, so a night-only ability starts to act at dusk. A timed effect whose list fails at
first is also stored suspended: it has no visuals and no sound, and its clock runs. When the list
passes at a later check, the effect starts with the time that is left. When it never passes, the
effect ends at its normal time and has done nothing. A potion follows the same rule. An effect with
a duration of 0 and no taper ends in its first update, so such an effect is skipped in practice.
With a taper it lives asleep for the taper time. An effect of an ability or a worn item stays,
whatever its duration says.

### Script events around sleep

A script of an `MGEF` exists only while its effect acts. The end of the acting is a full end for the
script, and the next start is a full start with a new instance.

| Change | Event on the target | Events on the effect's script |
| --- | --- | --- |
| Added, the conditions pass | `OnMagicEffectApply` | New instance, `OnInit`, `OnEffectStart` |
| Added, the conditions fail | `OnMagicEffectApply` | None, and no instance |
| Asleep to awake, each time | None | New instance, `OnInit`, `OnEffectStart` |
| Awake to asleep, each time | None | `OnEffectFinish`, and the instance ends |
| Ends while awake | None | `OnEffectFinish`, and the instance ends |
| Ends while asleep | None | None |
| Loaded from a save while asleep | None | None |

- An instance that ends loses its variables, state, registrations, and timers. The next one has the
  property values of the record again.
- The rules are the same for a timed and a constant effect, and for a duration of 0: an effect that
  passes its conditions gets `OnEffectStart` and `OnEffectFinish` in one update.
- `OnHit` follows the add too. It is sent for an effect that is added asleep, and not at a wake.
- A weaker peak effect that [waits](#stacking) for a stronger one follows the same table: waiting
  counts as asleep.
- A bound weapon effect neither ends nor falls asleep while its target attacks. It tries again each
  update. When the conditions pass again before that, the script gets no event.
- An archetype that stops itself while it starts gives its script `OnEffectStart` and no
  `OnEffectFinish`. Werewolf Feed always does this. Telekinesis, Grab Actor, Guide, Reanimate,
  Enhance Weapon, and Spawn Hazard do it when their start fails, as without a target.
- An actor without a running AI process does not update its effects, so they do not wake or end.

Example: a scripted self spell lasts 10 s. Its condition is true from 2.4 s to 5.5 s, and again from
7.2 s.

| Time | What happens | Events on the effect's script |
| --- | --- | --- |
| 0 s | Added asleep | None |
| 3 s | The check passes, it wakes | First instance: `OnInit`, `OnEffectStart` |
| 6 s | The check fails, it sleeps | First instance: `OnEffectFinish` |
| 8 s | The check passes, it wakes | Second instance: `OnInit`, `OnEffectStart` |
| 10 s | The time is over | Second instance: `OnEffectFinish` |

## Effects of abilities

A race and an actor's record hold abilities, and sometimes diseases or addictions. The game puts
their effects on the actor in one pass, which goes through:

- the actor's record;
- the race;
- the spells of the quest aliases the actor fills;
- one built-in default ability.

The pass applies every spell there that has no live effect. An effect is live until something
dispels it, also while its conditions fail, so the pass does not wake such an effect. Spells added
by a script are not in the pass.

| Event | Does an ended effect come back? |
| --- | --- |
| The next update of the actor | No |
| The body of a living actor is built, as when its cell loads again or a save loads | Yes |
| A real change of race of a living actor | The abilities of the old race end, and those of the new race start at once |
| The race menu closes | Yes, for the player |
| Resurrection | Only when the body is built the next time |
| A reset of an actor with a loaded body | Yes, because the body is built again |
| `AddSpell` with that ability | Yes, also for one added by a script |

Death ends every effect whose `MGEF` lacks the No Death Dispel flag, abilities too. When an NPC
drops to one of the two lowest activity levels, all its effects end. A script-added ability then
stays in the spell list, but only `AddSpell` starts it again.

## Stacking

Two applications of the same effect are two effects, and each holds its own share of the slot. Two
rules change that:

- No Recast: "Once the magic effect is applied to a target, it cannot be cast again on the same
  target until it has worn off or been dispelled." A second application while the first runs is
  refused and counted.
- Peak Value Modifier keywords: peak effects with the same actor value and the same keyword
  form one group, and only the one with the largest size acts. An effect that sleeps because of its
  own conditions does not count, so the next one acts. The weaker one is not dispelled.
  It stays on the actor, and when the stronger one ends, it acts again at once with the time it has
  left. Its time runs on while it waits, so it can end without acting again. Example: Oakflesh
  (60 s), then Ebonyflesh (60 s) 20 s later: Oakflesh ends 40 s after that, while it waits.

The same spell cast again by the same caster replaces the older cast. Between two peak effects of
equal size, the newer one acts.

The keyword is the `MGEF`'s associated item, not its `KWDA` list. The install shows who shares one:

- Every armour spell, from `ArmorFFSelf0` (Oakflesh) up, names `MagicArmorSpell`. The perk
  bonus effects beside them name their own keywords, such as `MagicArmor30Perk`, so a perk bonus
  never replaces the spell.
- Fortify enchantments, such as `EnchFortifyHealthConstantSelf` and
  `EnchFortifyOneHandedConstantSelf`, name no associated item. So four worn fortify items all
  apply: the rule never compares them.

UESP agrees on the result for armour spells: "Armor spells do not stack. They are concurrent with
the effect of the strongest spell taking precedence over other armor spells"
(<https://en.uesp.net/wiki/Skyrim:Armor_(spells)>).

## Tapering

An `MGEF` can go on after its duration ends. The Creation Kit wiki gives three numbers
(<https://ck.uesp.net/wiki/Magic_Effect>, Tapering):

- Taper Duration: how many more seconds the effect lasts.
- Taper Weight: the share of the magnitude when the duration ends. 0.5 is half as strong.
- Taper Curve: how fast the share falls. A negative curve makes it grow.

At $`t`$ seconds after the duration, the magnitude is

```math
\text{magnitude} \times \text{weight} \times
\left(1 - \frac{t}{\text{taper duration}}\right)^{\text{curve}}
```

Over the whole taper, a damage effect takes about
$`\text{magnitude} \times \text{weight} \times \text{taper duration} / (\text{curve} + 1)`$
(<https://en.uesp.net/wiki/Skyrim:Magic_Overview>, Tapering Durations).

Each frame pays the magnitude at $`t`$ times the frame time. Here $`t`$ is the elapsed time after
the frame time was added, and the taper applies as soon as less than the taper duration is left. So
the frame that crosses from the duration into the taper pays the taper value for its whole length,
and the last frame pays nothing when the curve is above 0.

An effect with no duration still tapers. Firebolt "deals fire damage and sets targets on fire,
dealing 30% damage and scaling down quadratically over 1 second"
(<https://en.uesp.net/wiki/Skyrim:Firebolt>). Its fire damage effect has weight 0.3, curve 2, and
a taper duration of 1. So the hit takes the full 25 at once, and the taper starts in the same frame.
The first step at 60 frames per second is
$`25 \times 0.3 \times 0.983^2 \times 0.0167 \approx 0.12`$, and all steps add about 2.44. The
sum stays a little below the 2.5 of the formula, because each frame uses the value at its end. At 30
frames per second it is about 2.38.

The wiki says a Recover effect keeps its magnitude in the taper: "taper weight is always 1 and
taper curve is always 0". The taper duration still makes it last longer. So a held effect keeps
its full modifier for the whole taper duration, then hands it back. A constant effect has no
duration, so it has no taper.

## Active effects in a save

A save keeps every active effect on an actor, also the constant ones of abilities and worn items. It
holds the elapsed time, the duration, the caster, the source item, the effect number, and marks that
the effect has started, has finished, and is asleep. So after a load:

- The effect goes on, and it is not a new one. Its script keeps its variables, state, registrations,
  and waiting calls. `OnInit` and `OnEffectStart` are not sent again.
- An effect that was asleep has no script instance, and the load tests no conditions. The next check
  comes when the saved elapsed time passes its next full second.
- An effect that cannot be built again is dropped with its script. This happens when its spell or
  effect is gone, or when the effect has another archetype.
- An actor that is not in the save gets new effects with their start events.

What the load does to worn items is on [item enchantments](item-enchantments.md#a-worn-item).

## Hit notices

When the player's spell lands on a named actor:

- A level-capped effect (Calm, Fear, Frenzy, Rally, Banish, Command Summoned, Disarm,
  Reanimate) that meets a target above its level shows `sMagicEffectResisted`, filled with the
  target and the spell: "Bandit is too powerful for Calm.".
- Otherwise, when the target refused every entry it got, the HUD shows
  `sMagicEffectNotApplied`: "Bandit resisted Calm.". A touch spell of the ordinary spell type
  never shows this line. A touch power still shows it.

The first line shows once for each effect entry that the level cap refuses; it is not a count.
For the second line, the game counts the entries tried on the target and the entries refused. The
line shows once, when the two numbers are equal and not 0. Both lines need the player as the
caster. The second also needs a name on the target and on the spell.

The two settings' names read swapped against their texts.

A poison dose that lands an effect on the player shows `sPoisoned` ("You have been poisoned.")
once per dose, whoever applied it.

## Potions and ingredients

Consuming removes one unit and applies what the item does. A consume that applies nothing still uses
the unit, as drinking such a potion does in the game.

`ALCH` applies its whole effect list. `INGR` applies only its first effect. UESP:

> Ingredients listed in bold have that effect as their first, meaning that eating a sample of that
> ingredient will provide a small version of that effect.

Which effects eating an ingredient reveals is a different question: the Experimenter perk changes
it, and it belongs to alchemy, not to applying effects.
