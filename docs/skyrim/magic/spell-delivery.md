---
type: Game Behaviour
title: Spell delivery
description: Spells that leave the caster - which deliveries run, spell projectiles, touch reach, which actors a landed spell reaches, the EFIT area unit, the wards, absorption and walls that stop a hit, resistance scaling, and what a hit tells the combat loop.
tags: [engine, magic, spells, projectiles, resistances, combat]
---

# Spell delivery

A spell that leaves the caster is delivered to something else. Casting itself is on the
[spellcasting](spellcasting.md) page.

## Which deliveries run

The delivery values are the record's own, from `MGEF` `DATA` and `SPIT`: 0 Self, 1 Touch, 2 Aimed, 3
Target Actor, 4 Target Location (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/MGEF>). UESP's
Magic Overview describes the shapes:

> Spells that don't target the one using them vary in range: some only work on touch, several are
> fired as projectiles, some are maintained as a short-ranged spray, and a few (primarily Master
> level spells) affect everything within a certain distance of the caster.
> (<https://en.uesp.net/wiki/Skyrim:Magic_Overview>)

| Delivery | Fire and forget | Concentration |
| --- | --- | --- |
| Self | Applies to the caster; an entry with an area reaches the actors around the caster instead | Applies to the caster, renewed every 0.25 s |
| Aimed | Fires the `MGEF`'s `PROJ` | Applies to whatever the aim ray reaches, renewed every 0.25 s; a flame `PROJ` launches at its own interval |
| Target Actor | Applies to the [actor at the crosshair](#target-actor), within `SPIT` range | The same, renewed every 0.25 s |
| Touch | Applies to the [actor in front](#touch) within touch reach | The same, picked again every 0.25 s |
| Target Location | Lands where the player aims, or waits there as a rune. [An NPC](#an-npc-and-a-target-location) picks no place | No spell has this shape |

The table is for a cast from a hand. A script's `Cast` has no range test for touch and target actor,
and a self spell with a target lands on the target
([each delivery](../scripting/papyrus-spell-natives.md#each-delivery)). What a renewal does is on
[the cast](spellcasting.md#the-cast).

A concentration cast at a target actor finds its actor again at each application. No spell on the
install is a concentration cast at a target location.

A self cast with an area is a cloud around the caster. The CK wiki "Spell" page says "effects with a
non-zero Area are AoEs centered at the caster, affecting every actor in range *except* the caster",
and "if a spell has an Area, then it will never affect the caster"
(<https://ck.uesp.net/wiki/Spell>). Vanilla `Harmony` and `FireStorm` have this shape.

## Target location and runes

A target-location cast lands at the point the caster's aim ray reaches. The reach is the `SPIT`
range times perk entry point 88 (Mod Spell Range (Target Loc.)), the entry point of Rune Master:
"Can place runes five times farther away" (<https://en.uesp.net/wiki/Skyrim:Destruction>).
The range is in feet, at 22 world units a foot, and a range of 0 or less reaches 5000 units. So
Fire Rune, range 20, reaches 440 units.

The player's aim ray starts at the casting hand's magic node, not the camera. It follows the
character's own heading and pitch, not the camera's, in first and third person alike: forward is
(sin heading × cos pitch, cos heading × cos pitch, -sin pitch). The heading also adds a yaw offset
the game keeps for the player only. It collides as spells do. A hit actor gives that actor's feet
position; any other hit gives the hit point, with no drop to the ground. The rune's projectile
starts there, turned to match the casting hand. When the ray hits nothing, a target-location effect
with a projectile, such as a rune, fails: no rune appears, the cast is interrupted, and the spell
type's failure sound plays at the caster, with an empty message. The sound is the default object
`MFSN` (Magic Fail Sound, `MAGFailSD`), or `SFSN` (`MAGFailShoutSD`) for a shout. A cast with too
little magicka goes through the same failure step and plays the same sound. Whether magicka is still
spent is not known. Every 0.2 s the crosshair shows a valid target only when the ray hits static,
terrain, or ground collision; this changes only the crosshair.

### An NPC and a target location

Only the player's aim picks a place. An NPC picks none, in a hand cast and in a script's `Cast`
alike:

- An effect with a projectile, such as a rune, is refused, because no surface was picked. Nothing
  lands. Example: `FireRune.Cast(GuardRef)` places no rune.
- An effect without a projectile lands at the NPC's own casting node. It moves to the nearest
  navmesh when the magic effect has its "snap to navmesh" flag. With that flag, the cast fails when
  no place is found.

After a refusal a hand cast plays the fail sound and stops. A script's `Cast` does nothing and logs
nothing. A script's cast with the player as the source uses the player's aim.

### Runes and other location spells

A spell whose effect carries the `MagicRune` keyword waits at the point as a [rune](runes.md).

Any other target-location spell applies at once to the actor the ray struck and to whoever stands
inside an entry's area.

The install has 1,452 `SPEL` records: 733 self, 451 aimed, 155 touch, 74 target location, and 39
target actor. Five spells are concentration casts at a target actor, such as `HealingHands` (Heal
Other).

## Touch

A touch spell picks its target at the spell-fire event of the hand, not at the release of the
button. The release only plays the release clip, and no contact event of that clip is used. When
the graph never sends the event, nothing lands, and there is no time limit.

- The reach is the unarmed reach of the race times the actor's scale, 96 units for a Nord. It is
  measured between the bodies: the distance of their centres less both radii.
- The target must be within 35 degrees to each side of the character's heading. For the player the look
  offset is added to the heading.
- The actor with the smallest angle wins, not the nearest one.
- A target that a script gave is used without a test of reach or angle.

| | Player | NPC |
| --- | --- | --- |
| Candidates | Loaded actors near it, not its mount | The player, and every living loaded actor near it |
| Dead bodies | Allowed, within 70 degrees | Never |
| Line of sight | At least one body point must be visible | Not tested |
| Locked target | It is the only candidate | None |

An NPC's touch is not limited to its combat target, so it can land on a friend. A touch that finds nobody
still counts and costs. An entry with an area is then centred on the caster.

## Target actor

A Target Actor spell of the player takes the actor under the crosshair, as the activation finds it.
When there is none, a straight ray leaves the hand along the character's heading and pitch, as long
as the range of the spell. Nothing is turned toward a target.

## Spell projectiles

The `PROJ` is found by the form ID the `MGEF` holds, not through an `AMMO`.

The player's aimed projectile starts at the magic node of the casting hand. It leaves along the
character's own heading and pitch, without the tilt of an arrow. The
[auto-aim](../combat/assist.md#turning-the-projectile) may then turn it a little.

Aimed concentration without a flame `PROJ` fires nothing. It uses the aim ray and applies to
whatever the ray reaches, at the start and then every 0.25 s while it is held. With a flame `PROJ`,
the flamethrower shape, the game launches that projectile at the start and again after each relaunch
interval ([held flames](../scripting/papyrus-destruction.md#held-flames)). The ray is taken again on
every application, so moving the beam off a target stops applying to it while the cast keeps running
and costing.

A `PROJ` of type cone, such as the one of the Unrelenting Force shout or `Disarm`, meets the world
in another way. On every step it handles each object its sphere overlaps, and each object only once
per cone. It does not stop at walls. The rules for what it hits are in [cones and
walls](#cones-and-walls). A `PROJ` of type flame, such as the one of `Flames`, `FrostSpray`, or a
dragon's breath, is not a cone. It hits only with the rays of its [launches](flame-spells.md), and
has none of the cone's push, object list, clear-line test, or object spell. The game's rule for the
ground below a cone:

- Each frame the cone adds the frame time to a counter. When the counter reaches
  `fConeProjectileEnvironmentTimer` (0.125 s in `Skyrim.esm`; 0.1 built in), it goes back to 0, so
  the test runs at most once a frame.
- The test casts one ray straight down from the cone's centre, `fConeProjectileEnvironmentDistance`
  units long (192; 500 built in). The cone's radius divided by about 70 is added to it, a radius in
  physics units added to a length in world units, so in practice the ray is 192 units.
- It also finds the water surface under the cone. The water is near when it is within 192 units
  of the cone's height, above or below it.
- When the ray hits ground no farther than the water, the cone's impact plays at the hit point,
  with that surface's material, such as a scorch mark. Otherwise, when water is near, the
  cone splashes on the water. The splash value is (height difference ÷ 192) × cone radius in physics
  units × 100, where the 100 is built in. It goes through the [size steps of a loose
  body](../physics/impulses.md#water) for the sound and the particle's scale. One
  [ripple](../rendering/water.md#rain-and-wading) comes with it. The particles are [shared](../physics/impulses.md#shared-splash-models), so
  one cone shows at most three at once.
- The cone flies on in every case. The test only places ground marks and splashes.

The cone is a sphere that grows as it flies: radius = `PROJ` collision radius + distance flown ×
tan(`PROJ` cone spread in degrees); a spread of 0 or less does not grow. It is removed once the
distance flown passes the `PROJ` range. Example: a cone 100 units above a stone floor leaves a
scorch mark below it every 0.125 s; at 250 units above the floor it leaves none.

A spell projectile that meets a body on the trigger, projectile zone, or gas trap layer sends the
hit event and flies on to its next contact. When the body is on `L_TRIGGER`, the spell also reaches
the object that owns it. What stops a projectile is on the
[projectiles](../combat/projectiles.md#what-stops-a-projectile) page.

### Cones and walls

On each step the cone goes through every object its sphere overlaps. It handles each object at most
once per cone:

- An actor, alive or dead, is hit once, when a clear line reaches it (below). A cone never pushes
  an actor's body; Unrelenting Force pushes actors through its magic effects.
- A movable physics object, such as loose clutter, is pushed, once per body, when the one ray to
  its contact point is clear. The object itself can block that ray.
- An activator, talking activator, flora, furniture, door, or container gets the cone's spell when
  the ray to its contact point is clear. This ray ignores the object itself. When the push already
  passed its ray, that result is used again. The spell goes on through the normal step of a
  projectile hit on a target: its effects start on the object, and its area searches for actors
  around the contact point. No `OnHit` is sent.
- An object on the trigger, projectile zone, or gas trap collision layer gets an `OnHit` and
  nothing more: no push and no spell. Its arguments are the shooter, the weapon or else the spell,
  and the `PROJ`; the power, sneak, bash, and blocked flags are false. It gets one on every step
  the cone overlaps it, not once per cone. An activator whose `KNAM` names a keyword gets it only
  when the spell or one of its magic effects has that keyword. When it does not, the activator is
  handled like any other object: pushed if it moves, and given the spell if it can take one.
- A live projectile whose `PROJ` collision layer has the trigger flag is detonated and gets the
  same `OnHit`. In the data that layer is `L_SPELLTRIGGER`, which only spells and cones collide
  with. Ten `PROJ` use it, all lobbers: the Fire, Frost, and Lightning rune spells, the three
  `TrapRune*Projectile`, the Dragonborn Ash, Frenzy, and Poison runes, and
  `DLC2ExpSpiderOilDecal`. A spell projectile that flies into a rune detonates it too. The rune
  explodes once, on its own next update.
- Static geometry, such as a wall, a floor, a rock, or a tree, does nothing. The cone does not
  stop, is not removed, and does not explode. It flies on through the wall until it passes its
  range. No ray is cast ahead of the cone.

A body moves when its motion type is dynamic, or its collision layer is large debris. A keyframed
or fixed body does not. A body that belongs to no reference is still pushed. The push:

- force F = `fConeProjectileForceBase` (0.5) x the `PROJ` impact force. The impact forces in
  `Skyrim.esm` are 50, 65, and 85 for the three words of Unrelenting Force, 10 for `Disarm`, and
  60 for Frost Storm. A term (90 - angle) x `fConeProjectileForceMult` is meant to add to it, but
  the angle is converted to radians twice and then raised to at least 90, so the term is always 0;
- F is multiplied by the factor of the body's collision layer, and by mass / 5 when the mass is
  below `fGameplayImpulseMinMass` (5), then by `fGameplayImpulseScale` (150);
- the impulse points from the launch point to the contact point. Its size is F x
  `fConeProjectileForceMultLinear` (1), in physics units (1 / 69.99 of a world unit);
- each axis of the spin is a random number from -1 to 1 x F x `fConeProjectileForceMultAngular`
  (0.5), in physics units.

| Collision layer | Factor | Built in | `Skyrim.esm` |
| --- | --- | --- | --- |
| biped, dead biped, biped without controller | `fGameplayImpulseMultBiped` | 0.2 | 0.04 |
| props | `fGameplayImpulseMultProp` | 0.1 | 0.1 |
| trap | `fGameplayImpulseMultTrap` | 0.15 | not set |
| large debris | `fGameplayImpulseMultDebrisLarge` | 1 | 1 |
| any other, such as clutter | `fGameplayImpulseMultClutter` | 1 | 1 |

Example: the first word of Unrelenting Force pushes a 2 kg clay pot on the clutter layer with
0.5 x 50 x 1 x (2 / 5) x 150 = 1,500, which is 21.4 in physics units.

The clear line to an actor starts at the cone's launch point. That point is taken once, when the
cone is fired, not from the cone's place now and not from the caster's place now. The game casts up
to three rays:

1. to the point where the sphere touches the target;
2. if that ray is blocked: to the actor's position raised by half its height;
3. if that ray is blocked too: to the actor's position raised by its full height, its top.

One clear ray is enough. A ray meets only static, animated static, tree, prop, terrain, and ground
collision. Actors, clutter, debris, and water never block it. A hit blocks the ray only when it
belongs to a placed object that is neither the caster nor the target; collision that no placed
object owns does not block. No `PROJ` flag changes any of this.

Example: an Unrelenting Force fired at two bandits, one in the open and one fully behind a wall,
reaches the first. It flies through the wall, but no ray reaches the second bandit, so the second
is not hit. A bandit whose head shows over the wall is hit, because the third ray reaches its top.

Vanilla nudges a cast toward a target. The game's rule is in [combat assist](../combat/assist.md).

## What a projectile shows

Every projectile in flight, an arrow or a spell, draws what its `PROJ` names
([projectile records](../formats/projectiles.md)):

- The `MODL` model at the projectile, with its +Y along the velocity. Its particle systems run
  and follow it. A beam is different: it does not fly ([lightning beams](lightning-beams.md)).
- The `DATA` light (offset 0x10) at the projectile, at its full colour.
- With the muzzle flash flag (0x08) and a `NAM1` model: that model at the launch point, along the
  shot, and the muzzle flash light (0x14), for the muzzle flash duration (0x2C). The light fades
  out over that time.

When a spell lands, its impact plays from the `MGEF` impact data set of the effect that names the
projectile, on the material it struck: the model, the decal, and the sound. An arrow keeps the
ammunition's chain. The `PROJ` explosion then goes off with its own model, light, and impact data
(explosions).

## What a landed spell reaches

The struck actor is the direct target and gets every entry. Then every actor inside the widest area
the spell carries is a bystander, and gets only the entries whose own area reaches it. Vanilla
`Fireball` is built for this: an area damage entry beside a point stagger entry, so the blast
damages everything nearby and staggers only what it hit.

- The caster is never caught by its own spell.
- The area also works for a spell without a projectile.
- A projectile that hit geometry still applies its area entries to whoever stands by the wall. A
  spell with only point effects reaches nobody there.

`EFIT` area is in feet. The game setting table names the unit outright
(`sMagicEffectItemFeet`), and vanilla `Fireball` has an `EFIT` area of 15, while UESP describes it
as "a fiery explosion for 40 points of damage in a 15 foot radius"
(<https://en.uesp.net/wiki/Skyrim:Fireball>).

The game uses 22 world units a foot for both spell range and `EFIT` area radius. Only a cloak
uses 21.333 (128/6).

One explosion detonates where a projectile or a rune goes off: the `PROJ`'s own, or the main
effect's ([a spell's explosion](../combat/explosions.md#a-spells-explosion)). It brings its
damage, sounds, model, image-space modifier, and placed object. The spell's own effects still
reach actors through its `EFIT` area.

## Who may be harmed

Each effect of a spell that reaches an actor is tested on its own, before the defences:

1. A ghost refuses it. Constant effects still work, and so do abilities on an NPC.
2. An effect with the `MGEF` Hostile flag, from another actor, needs a caster that may harm the
   target:
   - An NPC that is not in combat may harm anybody.
   - An NPC in combat may harm only the actors on the target list of its combat group. On anybody
     else the effect does nothing.
   - An NPC in combat whose current package has the "Ignore Combat" flag may again harm anybody.
   - The player may harm anybody, apart from a mount the player rides now whose race has the "Flies"
     flag. In practice that is a ridden dragon, in the air or not. A ridden horse is harmed.

The hit itself still counts: a ray or a projectile that meets such an actor ends there.

The test is made once, when the effect is added. An effect that already runs is not tested again when
the target leaves the list or the caster's package changes. A held spell is applied again and again,
and each time is tested. When one is refused, the old effect runs on until its own duration ends.

The contact enchantment of a weapon and a poison pass the same test, for each hostile effect. The
dose of poison is used up, also when the test refuses it. The blow itself has
[a stricter test](../combat/loop.md#whom-a-blow-may-harm).

A loss of `Health` is multiplied by the [difficulty](../combat/difficulty.md), in every frame for an
effect that runs. An effect with the Recover flag is not multiplied. God mode and the invulnerable
flag of the actor base stop the loss, but the effect still runs.

## Resistances on a hit

Only hostile effects are scaled. UESP states the rule for damage: "Magic Resistance decreases the
damage of any offensive spell by the displayed percentage"
(<https://en.uesp.net/wiki/Skyrim:Magic_Overview>). The `MGEF` Hostile flag is the record's word for
"offensive". A restore or a fortify arrives unscaled, so a healing spell is not resisted.

The multiplier is the one on the [actor values](../progression/actor-values.md#resistances) page:
Resist Magic first, then the `MGEF`'s own resistance value, multiplied, with the 85% cap for the
player only. A weakness is the same formula with a negative resistance: -30 points multiplies damage
by 1.3. The `SPEL` flag xEdit calls "Ignore Resistance" skips the whole step.

## Defences

Before resistance, each target runs three defences.

1. A wall. A bystander that a straight line from the impact to its middle does not reach takes
   nothing, so a fireball does not burn through stone. The actor the spell struck is never asked.
   The `SPEL` flag "Area Effect Ignores Line of Sight" skips this step.
2. A ward. A hostile spell from another actor goes into the target's Ward Power (actor value 63)
   instead of its body, when the target faces the caster within 45 degrees either side. UESP: "the
   angle of protection is pretty generous (around 90 degrees)"
   (<https://en.uesp.net/wiki/Skyrim:Ward>). The ward loses the spell's summed hostile magnitude. A
   spell stronger than the ward breaks it, and still does no damage: the holder is staggered and its
   casts end. The ward perk entry point Mod Ward Magicka Absorption Pct (71) gives back that share
   of what the ward held as magicka; vanilla `wardAbsorb` sets it to 0.25.
3. Absorption. Absorb Chance (actor value 83) is a percent chance to negate the spell and gain
   magicka equal to its base cost (<https://en.uesp.net/wiki/Skyrim_Mod:Actor_Value_Indices>). A
   spell the target cast on itself is never absorbed, and the `SPEL` flag "Disallow Absorb/Reflect"
   turns it off. Both vanilla sources raise that one value. The Atronach Stone's ability holds it at
   50. A Breton's Dragonskin is the greater power `PowerBretonAbsorbSpell` (`Skyrim.esm:0AA022`).
   Its one effect, `RaceBretonAbsorbSpellChance` (`0E40C6`), is a Peak Value Modifier on Absorb
   Chance with Recover set, magnitude 50 for 60 seconds. UESP: "a 50% chance to fully block a
   hostile spell" (<https://en.uesp.net/wiki/Skyrim:Dragonskin>).

UESP says "Spell Absorption is calculated before Magic Resistance", which fixes the order against
resistance.

Skyrim has no spell reflect. Reflect Damage (actor value 163) reflects melee damage only, so the
"Reflect" in the `SPEL` flag's name has nothing to switch off in the vanilla game.

## What a hit tells the fight

Only a hostile spell angers. Every arrow does. Healing a follower at range must not start a fight
with them. A projectile that ended in the air angers nobody, because it reached nobody.

A spell hit also raises [`OnHit`](spell-hit-events.md) on the target's scripts, also when the spell
is not hostile.
