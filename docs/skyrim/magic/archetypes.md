---
type: Game Behaviour
title: Magic effect archetypes
description: What each MGEF archetype does in the game, where each rule comes from, and the numbers
  behind it.
tags: [engine, magic, effects, combat, actors]
---

# Magic effect archetypes

An archetype is the code-based behaviour an `MGEF` record picks in its `DATA` block ([magic
records](../formats/magic-records.md)). How a timed effect is stored, ticked, and saved is on the
[magic](active-effects.md) page.

## Sources

- The Creation Kit wiki's Magic Effect page, archetype table
  (<https://ck.uesp.net/wiki/Magic_Effect>), read through the Wayback Machine
  (environment). Every quote below without another link is from it.
- UESP spell pages for numbers the wiki does not give:
  [Ward](https://en.uesp.net/wiki/Skyrim:Ward), [Cloak](https://en.uesp.net/wiki/Skyrim:Cloak),
  [Calm](https://en.uesp.net/wiki/Skyrim:Calm),
  [Absorb Health](https://en.uesp.net/wiki/Skyrim:Absorb_Health),
  [Slow Time](https://en.uesp.net/wiki/Skyrim:Slow_Time),
  [Block](https://en.uesp.net/wiki/Skyrim:Block) for Quick Reflexes, and
  [Conjuration](https://en.uesp.net/wiki/Skyrim:Conjuration) for Twin Souls and Dark Souls,
  [Magelight](https://en.uesp.net/wiki/Skyrim:Magelight),
  [Telekinesis](https://en.uesp.net/wiki/Skyrim:Telekinesis),
  [Command Daedra](https://en.uesp.net/wiki/Skyrim:Command_Daedra), and
  [Banish Daedra](https://en.uesp.net/wiki/Skyrim:Banish_Daedra).
- The Creation Kit wiki's [SetRace](https://ck.uesp.net/wiki/SetRace_-_Actor) page, for the
  script that turns a werewolf back.
- The game settings named below, read from the vanilla plugins.

Where the wiki writes "???" or "Not Used", that is all that is known.
Script, Concussion, Lock, Open, Disguise, and Spawn Scripted Ref are carriers. Script "has no
effect other than any Papyrus Scripts specified". The wiki marks Concussion "Not Used", says Lock
and Open cannot target objects, and gives "???" for Disguise. Spawn Scripted Ref's one vanilla
effect, Throw Voice, acts through its projectile's explosion, so the effect itself carries nothing.

## Actor values

- Absorb: "Does up to `<MAG>` damage to the target's attribute, and restores the caster's
  attribute by the amount of damage done. If not 'detrimental', will instead drain the caster
  to replenish the target." The caster gets what was taken, not the magnitude: a target with
  10 health left gives 10. A timed absorb pays each second, whatever the Recover flag says,
  because a held modifier cannot move health between two actors. An instant absorb's hit shader
  and art stay for `fMagicAbsorbVisualTimer` seconds (2.5 in `Skyrim.esm`), not the shader's own
  settle time (visual effects).
- Accumulate Magnitude: "Grants up to `<MAG>` of a chosen actor value, but starts at 0 and
  increases over time." With `MGEF` flag bit 30 set, as on every vanilla ward, the value builds
  up on each update and is never applied all at once, even though wards also set Recover:
  - Each update makes a step of rate × frame time, after a start delay of 0. The step is
    checked against the actor's current value of the actor value, with every other change in
    it, not against this effect's own total: when current + step is above the cap, the step
    becomes cap - current, which can be negative. The step is applied and added to the effect's
    running total, which can shrink and even go below 0.
  - For Ward Power the rate is (ward multiplier × the caster's skill + ward base) × magnitude.
    `Skyrim.esm` sets the multiplier to 0 and the base to 1.3 (`fMagicWardPowerMaxMult`,
    `fMagicWardPowerMaxBase`), so a magnitude 40 ward gains 52 per second and is full after
    about 0.77 s. For any other actor value the rate is a flat 1.0 per second.
  - The cap is the magnitude. For Ward Power, the actor's ward cap wins when it is above 0.
    The ward cap is set when a ward starts, to the largest magnitude among the actor's wards with
    the new one, and when a ward ends, to the largest among the others; never on an update.
    When the last ward ends, the cap goes back to none, and any damage left on Ward Power is
    cleared.
  - So two wards together stop at the cap, not at their sum: wards of 20 and 60 hold Ward Power
    at 60, not 80. When the 60 ward ends it takes away only its own total. If what is left is
    above 20, the next update of the 20 ward pulls Ward Power down to 20, and its own total
    shrinks to match.
  - When the effect ends, only the accumulated total is taken away.
  - Without bit 30, the effect is applied in one step at the start at the rate figure (1.3 ×
    magnitude for a ward, with no cap). Nothing accumulates, so the end takes away 0 and the
    bonus stays.
  - Blocking a spell, breaking the ward, and the ward sounds and hit art all work from the
    actor's current Ward Power. Early in the cast the ward is weaker because it is still
    building up.
- Invisibility holds the `Invisibility` actor value at 1, which detection reads. "This effect
  is automatically dispelled when the invisibility is broken". These actions of the invisible
  actor break it:
  - a successful activation of a reference;
  - a cast of any spell without an Invisibility effect;
  - a melee swing that finds an actor (a swing in empty air does not);
  - the release of an arrow or bolt;
  - the start of a dialogue with the player, for the NPC who is talked to.

  Being hit does not break it.

- Value and Parts: "A Fallout leftover used for stimpaks." It changes the related actor value by the
  magnitude times `fMagicVACPartTargetedMult`, and each of the seven body-part conditions
  (`PerceptionCondition` to `BrainCondition`, indices 46 to 52) by the magnitude times
  `fMagicVACNoPartTargetedMult`. No vanilla effect uses it, and no vanilla plugin sets either
  setting.
- Paralysis holds the `Paralysis` actor value at 1, as the wiki says, and is also an influence.
  "This archetype only works if the 'Recover' flag is set", so an effect without Recover is
  counted and does nothing.
  A living actor falls as a ragdoll at once and gets up when the effect ends
  ([paralysis on the body](../physics/ragdoll.md#paralysis)).

A held flag is always +1. The Detrimental flag does not make it -1.

## Influence

| Archetype | Wiki |
| --- | --- |
| Calm | "Lowers the Aggression of a target up to level `<MAG>` to minimum." |
| Frenzy | "Maxes the Aggression of a target up to level `<MAG>`." |
| Demoralize | "Lowers the Confidence ... Allies affected by Demoralize prior to combat will not flee until combat begins." |
| Turn Undead | "Causes the target to flee from the caster, similar to Demoralize." |
| Rally | "Maxes the Confidence of a target up to level `<MAG>`." |
| Paralysis | "Paralyzes the target." |
| Etherealize | "preventing them from dealing or taking damage" |

The level cap: Calm, Frenzy, Demoralize, Rally, Turn Undead, and Disarm work "up to level
`<MAG>`". A target above the magnitude is refused and counted. UESP's Calm page shows the
same rule with numbers: magnitude 9 works on "Creatures and people up to level 9".

Turn Undead "is hard-coded to require that the target have the ActorTypeUndead keyword". The
keyword is looked for on the actor's `NPC_` record and on its race.

Demoralize lowers Confidence, and Confidence sets the [strength
ratio](../combat/behavior.md#confidence-and-assistance) at which an actor in a fight flees. That is
why an ally does not flee before the combat begins. An actor with Aggression 0 is the exception: it
can also [flee outside a fight](../combat/fleeing.md#outside-a-fight).

Calm also stops combat. An attack on a calmed actor ends the Calm effect on that actor at once, and
other calmed actors stay calm ([UESP](https://en.uesp.net/wiki/Skyrim:Pacify_(effect))).

Frenzy on an actor in combat first stops that combat: the actor leaves its
combat group and forgets its targets. Then its Aggression rises, and it finds new targets by normal
detection. Others that fight it keep it as their target. When Frenzy ends while the actor is in
combat, its fight stops again, every combat group drops it as a target, and every loaded actor that
flees from it forgets it. When it is not in combat then, only its Aggression goes back. The actions
that break invisibility also end Etherealize. An attacker that fights others too fights on: only the
one actor leaves its group's target list. A fleeing actor stops when no foe is left on its list,
when its [strength ratio](../combat/behavior.md#confidence-and-assistance) is high enough, or when
it finds no way to flee. A foe on the list keeps it fleeing also when undetected. A hostile actor
that is not [on the list](../combat/loop.md#who-is-on-the-target-list) does not.

An effect with the "dispel effects with these keywords" flag ends every other effect on its target
that shares a keyword, at the moment it is added and before it starts. Effects of the same spell
stay. All normal Calm and Frenzy effects have the keyword `MagicInfluence`, and Calm has the flag.
So Calm on a frenzied actor works in this order:

1. Frenzy ends at once, with the end steps above, while the fight still goes on.
2. Calm starts at the target's next effect update. It stops a fight that still runs, takes the
   target out of all combat groups, and changes Aggression.

Calm and Frenzy run at once only when the Calm has no keyword, as in `MQ201` and two Dragonborn
book effects. Calm then stops the fight, and Frenzy goes on. Each effect adds its own share to
Aggression when it starts. The share is the wanted value minus the Aggression at that moment; Calm
wants -1 and Frenzy wants 3. So the later one wins while both run. When one ends, only its own
share is taken away. So when the later one ends first, the result of the earlier one is back. When
the earlier one ends first, the sum can fall below -1 or rise above 3.

Example: Aggression is 1. Frenzy adds 2, so it is 3. Calm then adds -4, so it is -1. Frenzy ends
and takes away 2, so it is -3. Calm ends, and it is 1 again.

## Effect list

- Dispel: "Removes magic effects with a duration from the target." Constant effects stay.
- Cure Disease removes effects whose source is a `SPEL` of type Disease, one of the race or the
  actor's record too. The spell stays in the spell list ([diseases](diseases.md#what-cures-it)).
- Cure Addiction does the same for the type Addiction. The wiki marks it "Not Used".
- Cure Poison removes effects whose source is an `ALCH` with the Poison flag.
- Cure Paralysis removes Paralysis effects. UESP notes Skyrim itself has no Cure Paralysis
  spell.

## World

- Stagger: "Staggers the target. ... Duration determines how long before the target can be
  staggered again." While a stagger effect runs, a new one is ignored. An NPC plays the combat
  loop's stagger; the player's graph gets `staggerMagnitude` and then `staggerStart`.
- Spawn Hazard: "Creates the specified Hazard object at the target." The rules are
  on [world effects](world-effects.md#spawn-hazard).
- Bound Weapon: "Creates the specified Weapon, and dispels it when the duration expires or the
  weapon is sheathed." The weapon is added and equipped, then unequipped and removed when the
  effect ends. Sheathing the player's weapons ends every bound weapon effect the player
  holds.
- Disarm: the weapon in the target's right hand falls to the ground ([world effects](world-effects.md#disarm)).
- Cloak: "While this spell is active, casts an effect spell on all targets in the area. ... the
  `<MAG>` of the Cloak effect is not the damage ... but the radius". UESP: cloaks hit only actors
  "hostile to you", and "casting a second will cancel the first". The radius is in feet, and 128
  units are 6 feet (<https://ck.uesp.net/wiki/Unit>). A cloak whose conditions fail is suspended and
  casts nothing, so Shield Charge only acts during a charge.
- Slow Time: "Slows time for all but the player by the indicated amount (a multiplier, with 1
  being normal time)." The two speeds and the clocks are on
  [world effects](world-effects.md#slow-time).
- Summon Creature: "Summons the specified creature, placing them under the caster's control. On
  death, the creature automatically fades out and leaves no corpse." The effect runs on the caster.
  A target-location summon spell places the associated `NPC_` at the aim point, facing the caster.
  When the effect ends, the spawn is removed. A self-cast summon looks for room in front of the
  caster. With `s` the summon's 2D [bounds radius](../formats/records.md#object-bounds) and `c` the
  caster's, the aim point is the caster's position plus its facing times `c + s + 0.5 *
  fSummonedCreatureSearchRadius` (default 512), at the caster's height. The search for a free spot
  reaches out to `c + s + fSummonedCreatureSearchRadius` and needs `s` of clearance. A summon with
  `s` above `fPathingLargeActorRadius` (80) searches with large-actor pathing, which keeps off
  navmesh triangles marked "no large creatures".
- Reanimate: "If the target is dead, reanimate them, putting them under the caster's control." Its
  magnitude is the highest level it raises, as for Calm. A living target ends the effect at once.
  The corpse [gets up](#raising-a-corpse), and it falls dead again when the effect ends. Perk entry
  point 53 (Apply Reanimate Spell) picks a spell for the raised actor, as Dark Souls does.
- A caster commands one summoned or reanimated actor at a time. Perk entry point 68 (Mod
  Commanded Actor Limit) adds to that 1: Twin Souls allows "two atronachs or reanimated
  zombies". Past the limit, the actor whose effect has run longest goes. This happens when the new
  creature appears, so the old one still fights while the portal shows.
- A commanded actor follows its caster and fights the caster's foes, and foes fight it back
  ([combat allies](../combat/loop.md#allies)). A commanded actor that dies ends its effect, so a
  summon fades and a raised corpse stays down.
- A summon walks back to its caster once it is `fSummonedCreatureMaxFollowDist` away and stops
  `fSummonedCreatureMinFollowDist` from them. Its effect ends with [a fade](#the-end-of-a-summon).
- A Telekinesis or Grab Actor cast is refused while the player
  [holds anything](../physics/grab.md#magic-holds).

### Raising a corpse

A Reanimate effect raises a corpse in this order:

1. Its health is made full.
2. The [get-up clip](../animation/actor-state-graph.md) starts. It lasts 5.83 seconds. There is no
   test for water, so the same clip plays in water.
3. The clip sends `GetUpEnd` near 5.58 seconds. Only now does the actor count as alive, so only now
   can it move and fight. Before that it counts as dead.
4. When the effect ends, the actor dies again.

An actor with no usable graph or no body is alive at once, with no clip. The same is true for a
corpse that is not loaded.

The time of the effect starts with the effect, not with `GetUpEnd` (inferred). When the effect ends
before `GetUpEnd`, the body goes limp and stays dead. The game does not count a second death
(inferred).

A save during the clip:

- The save holds the actor as dead. It also holds who raises it, the spell, a mark for "is getting
  up", and the state and time of the clip. After `GetUpEnd` the save holds the actor as raised.
- The load puts the clip back, and the mark stops the load from making the body a ragdoll. So the
  rise most likely goes on, and the actor lives at `GetUpEnd` (inferred, not seen in the game).
- The save holds the elapsed time of the effect. An effect of 60 seconds that is saved after
  4 seconds has 56 seconds left.

The actor can also unload during the clip. The result follows its
[process level](../ai/ai-process-levels.md):

| Change of level | Result |
| --- | --- |
| High to Middle-high: the cell detaches, but its bodies are still in memory | The rise ends at once, and the actor is alive. A walk away or a door most likely does this (inferred) |
| High to Middle-low or Low: the body is gone first | The game forgets the rise, and the actor stays dead (inferred). A fast travel may do this (inferred) |

A raised actor whose cell leaves memory in the running game comes back dead. Only the load of a save
keeps it raised.

A script's `Resurrect` is different. No get-up clip plays, the graph goes back to its default state,
health is full, and the actor stands at once. An actor that is not loaded changes its state, and
stands when it loads.

### The start of a summon

The game starts the summoned-start action on a summon once its body has loaded. In vanilla only the
fire, frost, and storm atronachs have a clip for it, `summonStart`. They act when that clip ends.
Every other summon acts at once.

The portal is the Hit Effect Art of the magic effect, `SummonTargetFX` in vanilla. The creature
appears when the art sends its `PlaceActor` event, or after 4 s at the latest. The art goes when it
sends `EndAnim`, or 2 s after the effect ends.

A save while the portal shows keeps the elapsed time of the effect, the place and angle, and the
state of the portal's animation. The load builds the portal again at that place, and its animation and
the time go on from there. So exactly one creature appears, at the event or at 4 s. When the caster
no longer exists, the effect ends without a creature.

### The end of a summon

When the effect ends while the creature lives, the result follows its [process
level](../ai/ai-process-levels.md):

- At the High level it is killed without losing health. It then fades from solid to clear in a
  straight line over `fSummonedCreatureFadeOutSeconds` (1.5 in `Skyrim.esm`), and is disabled and
  deleted.
- Below the High level it is disabled at once, with no fade.

When the creature dies, the effect ends at its next update, and the same fade runs.

The game itself plays no effect shader. The violet look comes from scripts on the creature's own
abilities, which play `AtronachUnsummonDeathFXS`: 0.5 s in, 2.0 s full, 0.5 s out. The scripts of the
three atronachs read `Health` at the death. Above 0 the effect ended, and they play the violet
shader. At 0 or below the creature was killed, and they play its death explosion. Dawnguard uses
`DLC1BonemanUnSummonFXS` and `DLC1DragonUnSummonFXS`.

## Cloak knock

Shield Charge knocks enemies down through its cloak. The cloak's spell `shieldChargeSpellDMG`
(`10CAAC`) holds one effect, `shieldChargeKnockbackConcAimed`: 4 points of Health over 1 second,
with the projectile `VoicePushProjectile01` (impact force 50) and the explosion
`PerkShieldChargeExplosion`. The explosion has force 0 and no knock-down flag, and no effect flag
asks for a knock-down, so the push can only come from the projectile. Dawnguard's
`DLC1VampireBatsKnockdown` cloak uses the same spell.

## Summons, races, and feeding

- Banish: "Banishes Summoned Actors up to level `<MAG>`." The summon goes, and the effect that
  held it ends. Command Summoned: "Takes control of Summoned Actors up to level `<MAG>`." The
  summon follows its new caster for the time its own effect has left; UESP's Command Daedra
  spell has a duration of 0. Both refuse an actor that nobody summoned, and both cap the level.
- Werewolf and Vampire Lord: both act on the caster, which in vanilla is the target too. They put
  the weapons away at once and interrupt the casts of both hands. The associated race is only loaded
  early. The effect's script changes the race with `SetRace`, when the animation sends the event
  `SetRace`, and it works on an NPC too. `SetRace` does nothing on a dead actor or for the same race.
  It changes the race of the base actor, which remembers its first race, and the save keeps both. A
  cell reset or a respawn does not give the first race back. Only a levelled NPC gets the race of its
  new roll then. `SetRace` without a race sets the first one again.
  For the player, the effect also blocks some controls and menus and puts the display in its beast
  form state. Its end only takes these two away: a script must set the race back.
- Werewolf Feed: "When cast on a dead actor, sets the HasBeenEaten property on actor from 0 to
  1." A living target is refused.

## Light and Enhance Weapon

- Light: "Creates the specified light object." On an actor, the associated `LIGH` hangs on the node
  `AttachLight` of the Hit Effect Art, or on the art's root without that node. It is made once the art
  has loaded. Without a Hit Effect Art an actor gets no light. The game never reads
  `fMagicLightForwardOffset`, `fMagicLightSideOffset`, and `fMagicLightHeightOffset`.
  - The place beside the head comes from `LightSpellActorFX.nif`. Its moving node starts at
    (-3.4, 40.2, 20.3), rises for 1.3 s, and then loops every 7.33 s near (14.4, 56.4, 80.8). At the
    end it fades in 1.3 s.
  - An actor has one such light. The highest magnitude wins, and the first wins a tie. When it ends,
    the next best effect gets the light. An actor that already has another light gets none. The game
    allows about 5 of these lights at once.
  - An aimed light, such as Magelight, "sticks where it lands" and stays there until its duration
    ends. There it is the light of its `PROJ`. On an actor it is the effect with its art.
- Enhance Weapon: "Any equipped (melee) weapon receives the specified enchantment until
  unequipped or until the effect wears off." The effect also holds its related actor value;
  Elemental Fury's is `WeaponSpeedMult`. Each melee hit applies the `ENCH`'s effects to the
  target, as a weapon enchantment does, without charge. Each hand is tested alone: every hand with
  a weapon that has no enchantment gets it, and a hand with an enchanted weapon is skipped. A bow,
  staff, or crossbow, or a bound weapon does not count. When no hand can take it, the effect is
  refused with `sMagicEnhanceWeaponNoWeapon` or `sMagicEnhanceWeaponWeaponEnchanted`. The right hand
  changes `WeaponSpeedMult`, the left one `LeftWeaponSpeedMultiply`, and both hands change both.
  Unequipping the weapon ends the effect. It makes no light: the glow is the art of the enchantment.

## Held effects

Detect Life, Telekinesis, Grab Actor, and Guide are concentration spells in vanilla. The game renews
one effect of a [concentration](spellcasting.md) spell every 0.25 s, so the hold goes on. These self
effects have no time limit and [end with the cast](held-spells.md#when-the-effect-ends).

- Detect Life: "Applies a visual effect to all valid targets in range." The range is the
  effect's area. A valid target passes the effect's own conditions as the subject: vanilla uses
  them to split the living from the undead and the indoor from the outdoor version. Each
  painted actor gets an effect of its own, with the hit shader.
  - Each landing, so every 0.25 s, looks for new targets. A target has a loaded model, is not a
    ghost and not the caster, and is in line of sight unless the spell ignores it.
  - The paint of an actor ends when it is further from the caster than the area (feet × 22 units),
    which is tested every frame, or when the cast ends. Conditions that fail later do not end it, so
    an actor that turns hostile keeps its first colour. Death ends it, unless the effect has the
    No Death Dispel flag, as Detect Dead has.
  - A timed one searches once and drops nobody by distance. It is saved with its elapsed time, and a
    load paints on for the rest. A held one ends in its first update after a load.
  - Aura Whisper looks alike, but its effects are Script effects with a hit shader. It searches
    once, at the shout.
- Telekinesis: "Applies the Telekinesis effect to the target object ... This will also set the
  boolean actor value Telekinesis to 1". The first landing takes the nearest loose body on the
  aim ray that Telekinesis [can hold](../physics/grab.md#starting-a-grab), within
  `fMagicTelekinesisBaseDistance` times `fMagicTelekinesiDistanceMult` (2100).
  How it is held and thrown is on the [grab](../physics/grab.md#magic-holds) page.
- Grab Actor: "Can pick up and throw selected NPC." The search reaches 750 units along the aim. The
  actor is held on the aim ray at `fMagicGrabActorMinDistance` (120) units, and the caster's
  `GrabActorOffset` only adds height. It is a [ragdoll](../physics/grab.md#magic-holds) meanwhile.
  The `Grabbed` actor value is 1, and the actor counts as paralysed. There is no level
  or mass limit. The actor needs a loaded model and must pass the effect's conditions: those of
  `DLC1VampireGrabActorEffect` refuse children, and actors with the keyword `ImmuneParalysis`
  except the player. Saving or loading ends the effect.
- Guide: "Creates a trail of Hazard objects from the caster to the nearest quest target." The
  trail follows the navmesh path to the nearest tracked quest target or the player's own map
  marker, whichever is nearer, one hazard every
  `fMagicGuideSpacing` (46) units, at most `iMagicGuideWaypoints` (44). With no target the
  player sees `sMagicGuideNoMarker`, and with no path `sMagicGuideNoPath`.
  The path is searched once, when the effect starts. The trail does not follow the player, and a
  renewal does not move it. After a notice the effect ends itself but the spell goes on, so the next
  renewal makes a new effect and searches again. The same notice shows at most once in 5 s.
