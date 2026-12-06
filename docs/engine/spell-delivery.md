---
type: Subsystem
title: Spell delivery
description: Spells that leave the caster - which deliveries run, spell projectiles through the
  arrow pipeline, touch reach, which actors a landed spell reaches, the EFIT area unit, the wards,
  absorption and walls that stop a hit, resistance scaling, and what a hit tells the combat loop.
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
| Self | Applies to the caster; an entry with an area reaches the actors around the caster instead | Applies to the caster once a second |
| Aimed | Fires the `MGEF`'s `PROJ` | Applies to whatever the aim ray reaches, once a second |
| Target Actor | Applies to the aimed actor, within `SPIT` range | The same, once a second |
| Touch | Applies to the aimed actor within touch reach | Applies to the aimed actor within touch reach, once a second |
| Target Location | Lands where the caster aims, or waits there as a rune | Refused |

A refusal is the `deliveryUnsupported` failure, with a sentence and a count. A concentration cast
at a target actor works like an aimed one: each application finds the actor the aim ray reaches
within the `SPIT` range. A concentration cast at a target location is refused, and no spell on the
install has that shape.

A self cast with an area is a cloud around the caster. The CK wiki "Spell" page says "effects with a
non-zero Area are AoEs centered at the caster, affecting every actor in range *except* the caster",
and "if a spell has an Area, then it will never affect the caster"
(<https://ck.uesp.net/wiki/Spell>). OpenSky reads this per entry: an entry with no area still
applies to the caster. The area entries land like a blast at the middle of the caster's capsule, by
the rules below. Vanilla `Harmony` and `FireStorm` have this shape.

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
terrain, or ground collision; this changes only the crosshair. An NPC aims at the location of its
own target and ignores the range.

OpenSky aims the player's ray along the camera's direction from the casting hand, because the
player character turns with the camera.

A spell whose effect carries the `MagicRune` keyword becomes a rune. UESP: a rune is "cast on a
surface and triggered like a proximity mine". It waits at the point until an actor hostile to
its caster comes within the `explosionProximity` of the effect's `PROJ` (150 units for
`RuneFireProjectile`). Then the nearest such actor takes every entry, bystanders inside an
entry's area take theirs, and the `PROJ`'s explosion goes off at the rune, as a spell
projectile's impact does. The player keeps at most `iMaxPlayerRunes` runes (1 in the install),
after perk entry point 19 (Modify Max Placeable Mines), which no vanilla perk uses; a new one
removes the oldest, and a rune whose reference is already gone goes first.
UESP names no limit for NPCs, so OpenSky sets none.

A rune arms `fMinesDelayMin` seconds after it lands. Outdoors its trigger radius is multiplied by
`fMineExteriorRadiusMult`. When `iProjectileMineShooterCanTrigger` is not 0, the caster can set
off their own rune. These readings follow the setting names.

Differences from the game:

- A ray that reaches no surface places the rune at the end of the ray, in the air. The game
  fails the cast instead.
- The aim ray starts at the camera, and a foot is 128/6 units, not 22.
- Runes are not saved, and no rune mesh is drawn.

Any other target-location spell applies at once to the actor the ray struck and to whoever stands
inside an entry's area.

The install has 1,452 `SPEL` records: 733 self, 451 aimed, 155 touch, 74 target location, and 39
target actor. Five spells are concentration casts at a target actor, such as `HealingHands` (Heal
Other). Every delivery runs except a concentration cast at a target location, which none uses.

Touch reach is `fCombatDistance`, 141 units in the install, the same reach an unarmed swing has. A
touch spell lands on the actor the aim ray finds within that reach, at the moment of release. It
does not wait for a contact frame of the casting animation, because OpenSky does not play one yet.

What a delivery carries is fixed once, when the spell is cast: the spell, its plugin, the caster,
the whole effect list, whether any entry is hostile, the `SPEL` "Ignore Resistance" flag, and the
`PROJ` its `MGEF` names. A bow's damage follows the same rule. A spell in the air must apply the
spell that was cast, not whatever the caster has readied when it lands.

## Spell projectiles

There is one projectile pipeline. An aimed fire-and-forget cast fires its `PROJ` through the same
runtime an arrow flies through, with the same fixed step, integrator, impact query, and range and
lifetime limits. The arrow-only parts (spending ammunition, sticking in the surface, the
draw-scaled speed, and the upward tilt) apply only to an arrow
([projectiles](projectiles.md)).

The `PROJ` is found by the form ID the `MGEF` holds, not through an `AMMO`. A spell whose `MGEF`
names no `PROJ`, whose `PROJ` the load order lacks, or whose `PROJ` is hitscan or has no speed
launches nothing. That is a counted refusal, not a projectile standing still in the caster's face.

Aimed concentration, the flamethrower shape, fires nothing. It uses the aim ray and applies to
whatever the ray reaches, once at the start and once per second held. The ray is taken again on
every application, so moving the beam off a target stops applying to it while the cast keeps running
and costing.

A `PROJ` of type flame or cone, such as the one of `Flames`, `FrostSpray`, or the Unrelenting Force
shout, meets the world in another way. On every step it handles each object its sphere overlaps,
and each object only once per cone. It does not stop at walls. The rules for what it hits are in
[cones and walls](#cones-and-walls). The game's rule for the ground below a cone:

- Each frame the cone adds the frame time to a counter. When the counter reaches
  `fConeProjectileEnvironmentTimer` (0.125 s in `Skyrim.esm`; 0.1 built in), it goes back to 0, so
  the test runs at most once a frame.
- The test casts one ray straight down from the cone's centre, `fConeProjectileEnvironmentDistance`
  units long (192; 500 built in). The cone's radius divided by about 70 is added to it, a radius in
  physics units added to a length in world units, so in practice the ray is 192 units.
- It also finds the water surface under the cone. The water is near when it is within 192 units
  of the cone's height.
- When the ray hits ground no farther than the water, the cone's impact plays at the hit point,
  with that surface's material, such as a scorch mark. Otherwise, when water is near, a ripple
  plays on the water. Its size is (height above the water ÷ 192) × cone radius in physics units ×
  100, where the 100 is built in.
- The cone flies on in every case. The test only places ground marks and ripples.

The cone is a sphere that grows as it flies: radius = `PROJ` collision radius + distance flown ×
tan(`PROJ` cone spread in degrees); a spread of 0 or less does not grow. It is removed once the
distance flown passes the `PROJ` range. Example: a flame cone 100 units above a stone floor leaves a
scorch mark below it every 0.125 s; at 250 units above the floor it leaves none.

OpenSky follows this rule. A ripple's size becomes a water ring whose strength is the size ÷ 100,
at most 1.

### Cones and walls

On each step the cone goes through every object its sphere overlaps. It handles each object at most
once per cone:

- An actor is hit, once, when a clear line reaches it (below).
- A movable physics object, such as loose clutter, is pushed with a force that depends on the angle.
  This also needs a clear line.
- A non-actor object that a spell can target gets the spell, after the same clear-line test.
- A trigger volume, a trap gas volume, and some objects with special collision get a hit event
  and nothing more.
- Static geometry, such as a wall, a floor, a rock, or a tree, does nothing. The cone does not
  stop, is not removed, and does not explode. It flies on through the wall until it passes its
  range. No ray is cast ahead of the cone.

The clear line starts at the cone's launch point. That point is taken once, when the cone is fired,
not from the cone's place now and not from the caster's place now. The game casts up to three rays:

1. to the point where the sphere touches the target;
2. if that ray is blocked and the target is an actor: to the actor's position raised by half its
   height;
3. if that ray is blocked too: to the actor's position raised by its full height, its top.

One clear ray is enough. A ray meets only static, animated static, tree, prop, terrain, and ground
collision. Actors, clutter, debris, and water never block it. A hit blocks the ray only when it
belongs to a placed object that is neither the caster nor the target; collision that no placed
object owns does not block. No `PROJ` flag changes any of this.

Example: a Flames cone fired at two bandits, one in the open and one fully behind a wall, burns
the first. It flies through the wall, but no ray reaches the second bandit, so the second is not
hit. A bandit whose head shows over the wall is hit, because the third ray reaches its top.

OpenSky follows the actor rule: each actor is hit once, the cone flies on, and a hit needs one of
the three clear rays. Its line test uses the static collision of placed objects, and the land
does not block. OpenSky does not yet push movable objects with a cone or apply a cone's spell to
objects that are not actors.

There is no aim assist. Vanilla nudges a cast toward a target, and OpenSky aims exactly where the
camera points, as it does for arrows. The game's rule is in [combat assist](combat-assist.md).

## What a projectile shows

Every projectile in flight, an arrow or a spell, draws what its `PROJ` names
([projectile records](../formats/projectiles.md)):

- The `MODL` model at the projectile, with its +Y along the velocity. Its particle systems run
  and follow it.
- The `DATA` light (offset 0x10) at the projectile, at its full colour.
- With the muzzle flash flag (0x08) and a `NAM1` model: that model at the launch point, along the
  shot, and the muzzle flash light (0x14), for the muzzle flash duration (0x2C). The light fades
  out over that time.

When a spell lands, its impact plays from the `MGEF` impact data set of the effect that names the
projectile, on the material it struck: the model, the decal, and the sound. An arrow keeps the
ammunition's chain. The `PROJ` explosion then goes off with its own model, light, and impact data
([explosions](../formats/explosions.md#runtime)).

The light fades and the use of the velocity for the model's facing are OpenSky's choices. The
fade duration (0x30) and the decal link (0x54) are read by xEdit but not used.

### Lightning beams

A lightning spell's projectile has the type Beam. The bolt's whole shape comes from the
model's procedural lightning controller; no game setting shapes it.

| Projectile | Model | Speed | Range | Fade | Lifetime | Relaunch | Impact force |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `ShockBoltAim` (Lightning Bolt) | `Magic\LightningBolt02.nif` | 20000 | 3000 | 0.5 | 0.35 s | 0.15 s | 7 |
| `ShockBoltAimChain` (Chain Lightning) | `Magic\LightningBolt02.nif` | | | 0.6 | 0.4 s | | 10 |
| `ShockBoltAimStorm` (Storm Call) | `Magic\LightningBolt03.nif` | 90000 | 6000 | 0.5 | 0.35 s | 0.15 s | 56 |

`LightningBolt02.nif` holds three strands, each a lightning controller between `start` and
`end` nodes, with a `BeamEnd` node at the hit:

| Strand | Subdivisions | Branches | Length | Width | Child width | Arc offset | Fades | Active |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A | 6 | 0, variation 1 | 512 | 14 | 0.75 | 15 | child bolts only | 0 to 0.5 s |
| B, C | 6 | 1, variation 1 | 512, variation 30 | 5 | 0.5 | about 20 | main and child | 0 to 1.4 s |

One Lightning Bolt cast over time:

```mermaid
gantt
    dateFormat x
    axisFormat %S.%L s
    section Projectile
    Lifetime 0.35 s        :0, 350
    Relaunched bolt           :150, 500
    section Strands
    Strand A active        :0, 500
    Strands B and C active :0, 1400
```

Keyed float curves drive the generation, mutation, and arc offset over time, and the game
samples them each frame. Generation and mutation make the shape regenerate and drift; one
generation curve goes from 15 to about 18 at 0.125 s and to 45 at 0.5 s. Curve-driven
subdivision and branch counts round to whole numbers. The shader's alpha and colour curves run
about 1.33 s. How the branches are placed, and how the storm bolt picks its sky point, were not
found.

[WARNING] Near Riverwood OpenSky drew no bolt for Lightning Bolt or the Storm Call bolt, only a
small spark and a short light at the hit point.

## What a landed spell reaches

The struck actor is the direct target and gets every entry. Then every actor inside the widest area
the spell carries is a bystander, and gets only the entries whose own area reaches it. Vanilla
`Fireball` is built for this: an area damage entry beside a point stagger entry, so the blast
damages everything nearby and staggers only what it hit.

- The caster is never caught by its own spell.
- Bystanders are ordered by distance and then by key, so the order is always the same.
- Distance is measured to the actor's capsule, not its feet, so a blast at head height catches
  someone standing beside it.
- A projectile that hit geometry still applies its area entries to whoever stands by the wall. A
  spell with only point effects reaches nobody there.

`EFIT` area is in feet. This was measured: the game setting table names the unit outright
(`sMagicEffectItemFeet`), and vanilla `Fireball` has an `EFIT` area of 15, while UESP describes it
as "a fiery explosion for 40 points of damage in a 15 foot radius"
(<https://en.uesp.net/wiki/Skyrim:Fireball>).

The game uses 22 world units a foot for both spell range and `EFIT` area radius. Only a cloak
uses 21.333 (128/6). OpenSky uses 128/6 for both, from its own 128-unit capsule height for an
adult human. It is a setting, not a constant, so it can be corrected without changing the rule.

The `PROJ`'s explosion detonates where a projectile, an area spell, or a rune goes off: its damage,
sounds, model, image-space modifier, and placed object
([explosions](../formats/explosions.md#runtime)). The spell's own effects still reach actors through
its `EFIT` area.

## Resistances on a hit

Only hostile effects are scaled. UESP states the rule for damage: "Magic Resistance decreases the
damage of any offensive spell by the displayed percentage"
(<https://en.uesp.net/wiki/Skyrim:Magic_Overview>). The `MGEF` Hostile flag is the record's word for
"offensive". A restore or a fortify arrives unscaled, so a healing spell is not resisted.

The multiplier is the one on the [actor values](actor-values.md#resistances) page: Resist Magic
first, then the `MGEF`'s own resistance value, multiplied, with the 85% cap for the player only. A
weakness is the same formula with a negative resistance: -30 points multiplies damage by 1.3. The
`SPEL` flag xEdit calls "Ignore Resistance" skips the whole step.

Every scaled entry records the effect, the target, the resistance value, the base magnitude, and the
multiplier.

## Defences

Before resistance, each target runs three defences.

1. A wall. A bystander that a straight line from the impact to its middle does not reach takes
nothing, so a fireball does not burn through stone. The actor the spell struck is never asked. The
`SPEL` flag "Area Effect Ignores Line of Sight" skips this step. 2. A ward. A hostile spell from
another actor goes into the target's Ward Power (actor value 63)    instead of its body, when the
target faces the caster within 45 degrees either side. UESP:    "the angle of protection is pretty
generous (around 90 degrees)"    (<https://en.uesp.net/wiki/Skyrim:Ward>). The ward loses the
spell's summed hostile magnitude. A    spell stronger than the ward breaks it, and still does no
damage: the holder is staggered and its    casts end. The ward perk entry point Mod Ward Magicka
Absorption Pct (71) gives back that share    of what the ward held as magicka; vanilla `wardAbsorb`
sets it to 0.25. 3. Absorption. Absorb Chance (actor value 83) is a percent chance to negate the
spell and gain    magicka equal to its base cost
(<https://en.uesp.net/wiki/Skyrim_Mod:Actor_Value_Indices>). A    spell the target cast on itself is
never absorbed, and the `SPEL` flag "Disallow Absorb/Reflect"    turns it off.    Both vanilla
sources raise that one value. The Atronach Stone's ability holds it at 50. A    Breton's Dragonskin
is the greater power `PowerBretonAbsorbSpell` (`Skyrim.esm:0AA022`). Its one    effect,
`RaceBretonAbsorbSpellChance` (`0E40C6`), is a Peak Value Modifier on Absorb Chance with    Recover
set, magnitude 50 for 60 seconds. UESP: "a 50% chance to fully block a hostile spell"
(<https://en.uesp.net/wiki/Skyrim:Dragonskin>).

UESP says "Spell Absorption is calculated before Magic Resistance", which fixes the order against
resistance. That a ward comes before absorption is OpenSky's choice; no source orders the two.

Ward Power regenerates at 40 points a second, which refills a lesser ward in about a second, as UESP
describes it charging. The rate and the break stagger strength are OpenSky's choices. `IsWardState`
answers 1 while Ward Power is above 0 and 2 for one second after a break. Those values are taken
from the statuses of the Papyrus `OnWardHit` event, because the condition's own Creation Kit page
gives none. Treat them as unconfirmed.

Skyrim has no spell reflect. Reflect Damage (actor value 163) reflects melee damage only, so the
"Reflect" in the `SPEL` flag's name has nothing to switch off in the vanilla game.

## What a hit tells the fight

A landed spell reports to the [combat loop](combat.md) as an arrow does: the target is
angered, put in the fight, and staggered. Death is unchanged: the effect moves health, and the death
component answers when it reaches zero.

Only a hostile spell angers. Every arrow does. Healing a follower at range must not start a fight
with them. A projectile that ended in the air angers nobody, because it reached nobody.

A spell hit also raises `OnHit` on the target's scripts, with the `PROJ` named. `akSource` is
`None`, not the spell: the event carries a form ID, and a cast spell is identified by a load-order
key that a raw form ID cannot represent.
