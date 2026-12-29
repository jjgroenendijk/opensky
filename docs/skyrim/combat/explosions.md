---
type: Game Behaviour
title: Explosions
description: When a projectile explodes, how the game picks what an explosion damages, the mine
  trigger, and what an explosion leaves behind.
tags: [game, explosions, projectiles, combat]
---

# Explosions in the game

This page gives the game's rules for a projectile that explodes, and for the explosion itself. The
`EXPL` and `PROJ` fields are on the [explosion records](../formats/explosions.md) page. The push on
loose bodies is on the [impulses](../physics/impulses.md#explosions) page. The screen effects are on
the [explosion effects](explosion-effects.md) page.

## When a projectile explodes

A projectile explodes only when it names an explosion and its model is loaded.

- Without the `PROJ` flag Alt Trigger (`0x4`), it explodes at its first impact.
- With Alt Trigger, it works as a mine (below).

The explosion takes the projectile's position, shooter, and weapon. The impact normal becomes the
explosion's direction.

## Rotation

The explosion's rotation comes from what made it:

| Made by | Rotation |
| --- | --- |
| Projectile | The rotation of the projectile's model |
| Magic effect | The world rotation of the caster's casting node, such as the hand |
| Destruction stage | The world rotation of the blast node |
| Exploding body part | The rotation of the body part's node |
| `PlaceAtMe` | The rotation passed in |

- A magic effect's explosion has no rotation when the caster has no casting node.
- Each active [blast node](../scripting/papyrus-destruction.md#blast-nodes) of a destroyed object's
  model gets one explosion. Without one there is one explosion with the object's rotation.
- With the Always Uses World Orientation flag (`0x2`) the rotation is zero, whatever made it. The
  explosion then lines up with the world axes.

## The life of an explosion

```mermaid
stateDiagram-v2
    [*] --> Created
    Created --> Started: the model has loaded
    Started --> Hit: the age reaches the hit time
    Hit --> Pushed: one update later
    Pushed --> [*]: the age passes the life
```

- **Creation.** The rotation, the owner, and the cause are set. The placed object is made now,
  before the model has loaded.
- **Start.** This is the first update in which the model is loaded. The age is 0. The two
  sounds, the light, the camera shake, the model's animation, and the water splash begin. When
  the explosion has a cause actor, that actor makes a noise at the explosion, at the `EXPL` sound
  level. It needs no damage and no hit.
- **Hit.** This is the first update in which the age is at or past the hit time. First the impact
  data set plays. Then each object in reach is handled in this order: the `MNAM` image space
  modifier on the player, the damage, the enchantment, and the knockdown.
- **Push.** One update after the hit, the loose bodies in reach at that moment are pushed.
- **End.** When the age is past the life, the explosion is disabled and deleted.

The time of a frame is added to the age at the end of each update. So with a hit time of 0, the
start and the hit happen in the same update.

The hit time and the life come from the sequence `SpecialIdle_AreaEffect`. The root node of the
model must hold it. Case does not matter in the name.

- **Hit time.** The time of the first text key that starts with `Hit`, in any case, so `HitFrame`
  counts too. Later keys are ignored. Without the key or the sequence the hit time is 0.
  `explosionshock01.nif` has it at 0.133 s. `fallingdustexplosion01.nif` has five keys and uses
  the first, at 0.067 s.
- **Life.** 3 s, or the end time of that sequence when it is later. No other sequence counts.
  `fireballexp01.nif` ends at 2 s and lives 3 s. `fxalduinexplosion.nif` lives 14.167 s.
- **No model.** An explosion without a model never starts. It makes its placed object and nothing
  else. Three explosions in the masters have no model, such as `DLC2SRieklingHavokExplosion`.

The light starts at full brightness and fades in a straight line: `1 - 2 x age / life`, held
between 0 and 1. This value replaces the light's own fade value. With a life of 3 s the light is
at half brightness at 0.75 s and dark at 1.5 s.

## A spell's explosion

A spell with several effects still sets off one explosion per impact. The explosion comes from
the spell's main effect, the same effect that gives the hand art and the projectile
([spellcasting](../magic/spellcasting.md#casting-cues)):

- The main effect has the highest cost, cut to a whole number. On a tie, the earlier effect wins.
- An effect with `MGEF` flag bit 24 (`0x01000000`) is skipped. For a concentration spell, an
  effect with no projectile is skipped too.
- The cost is the effect's stored cost, at least 0. No skill or perk changes it, so perks do not
  change which effect is the main one.
- The choice is made when the projectile is launched, not when it lands.

Which explosion the projectile carries depends on the costliest effect with Aimed delivery. That
choice uses the same cost rules, without the concentration rule. A spell with no Aimed effect
launches no projectile.

- Its area is 1 or more: the main effect's `MGEF` explosion. When the main effect has none, no
  explosion goes off.
- Its area is below 1: the `PROJ` record's own explosion.
- An area counts as 0 when the `MGEF` has the No Area flag (bit 11, `0x800`).
- The explosion of any other effect is never used.

The explosion's radius is the area of the costliest effect of any delivery whose area is at least
1, times 22, times the explosion's scale. Without such an effect it is the `EXPL` radius, times 22
unless `DATA` flag bit `0x01` is set, times the scale
([radius](explosion-effects.md#radius)). When that costliest area effect is not Hostile, the
explosion is not hostile either.

Example: a Fireball has a fire damage effect, a cheap stagger effect, and a perk effect. Only the
fire damage effect is the main one, so only its fire burst and its screen effect show. An Ice
Spike never shows the burst of its Deep Freeze effect.

### How the effects reach the targets

The explosion does not carry the spell. The projectile's impact applies the effects, beside the
explosion:

- The actor the projectile hit directly gets every effect, whatever its area.
- The search radius around the impact point is the largest whole-number area among the effects,
  times 22. Effects with `MGEF` flag bit 25 (`0x02000000`) are left out of that largest area.
  With a radius of 0 no search runs.
- Each effect reaches each found actor within its own area times 22 of the impact point. An effect
  with area 0 reaches only the direct target.
- The caster, the direct target, and an actor with no loaded model are left out of the search.
- Each effect is added through the normal path, so its own conditions decide whether it applies.
- A chain explosion (`EXPL` flag `0x80`) on the largest-area effect, or on the projectile, skips
  the search. An effect whose own explosion is a chain explosion is not spread to the area
  targets.

The explosion of a `PROJ` counts only when the `PROJ` has the explosion flag (`0x02`). A flame
projectile with that flag works differently: after its explosion, the spell reaches every actor
inside the explosion's real radius, with no check per effect. No vanilla flame has the flag.

## Mines

```mermaid
stateDiagram-v2
    [*] --> Armed
    Armed --> Fuse: a hostile living actor inside the proximity radius
    Armed --> Fuse: hits an actor, with no proximity radius
    Fuse --> Exploded: fuse runs out
    Exploded --> [*]
```

- The proximity radius is the `PROJ` explosion proximity. In an exterior cell it is 1.6 times
  larger.
- Only a living hostile actor sets it off. The shooter does not.
- When an actor comes in range, the fuse is set to 0.2 seconds.
- The player must also pass a roll. The chance starts at 100 and goes through the perk entry
  point Calculate Mine Explode Chance. If the roll fails, that mine never checks the player again.
- While the fuse runs, a light blinks every 0.25 seconds. In the last 2 seconds the blink speeds
  up toward every 0.1 seconds.
- A mine with no proximity radius that hits an actor gets a short fuse.
- With no trigger, the fuse never ends.

Example: a rune with proximity 150 lies outside. A hostile wolf comes within 240 units. After
0.2 seconds the rune explodes.

## Damage

An explosion hits each object inside its radius once. The falloff is `1 - (d / R)^2`, where `d`
is the distance from the centre to the object's position, and `R` the explosion's
[radius](explosion-effects.md#radius). It is 0 at and past the radius. A large object can touch the
sphere and still have a falloff of 0, because only its position counts.

Some references are left out fully: an NPC who owns the explosion, a ghost, and an object that is
already destroyed or disabled. A player who owns the explosion takes no damage from it, but its
enchantment and knockdown can still reach the player.

When the source weapon has a skill, the damage is scaled by the shooter's skill:

```text
player: 1 + 0.5 x skill / 100
NPC:    1 + 2 x skill / 100
```

- An object that is not an actor takes the damage times the falloff as destruction damage
  ([destruction](../scripting/papyrus-destruction.md#in-the-game)).
- An actor needs a clear line from the explosion, unless the `EXPL` flag Ignore LOS (`0x10`) is
  set. The line starts 24 units from the centre along the explosion's direction, and ends at the
  actor's centre, or at the camera for the player. When the explosion points almost straight
  down, a hit closer than 3 units to the start does not block the line.
- An explosion from a spell effect that is not hostile deals no damage at all.
- The `EXPL` enchantment is cast on every actor the explosion reaches, at full effectiveness. The
  falloff does not scale it. The shooter casts it, so its effects count as the shooter's. It
  reaches a player who owns the explosion only when it has no hostile effect.
- When the source is not an actor, the enchantment has no caster actor. `OnMagicEffectApply` gets
  None as the caster. The cast sends no `OnHit` and starts no combat and no crime. The cause of
  the explosion is not passed on to the enchantment.
- The radius is the `EXPL` radius, times 22 unless `DATA` flag bit `0x01` is set, times the launch
  scale. For a spell effect with an area above 0, it is the area times 22 times the scale instead.

### The OnHit events

An explosion sends `OnHit` before it takes health:

1. Every object with a falloff above 0 gets the first event, actors and other objects. It comes
   before the test of the line, so a wall does not stop it. It also comes when the damage is 0, when
   the explosion is not hostile, and to a player who owns the explosion. The aggressor is the
   [cause](../physics/traps.md#the-cause-of-a-trap) of the explosion, or None. The source is the
   weapon that fired the projectile, else the `EXPL`. It is never the spell.
2. An actor that goes on to the damage gets a second event, also when the damage is 0. It needs a
   clear line and a hostile explosion, and it is not for the owner. The aggressor is the owner when
   that is an actor, else None. The source is the weapon, else the `WEAP` "Unarmed" (`0x1F4`).

The projectile is None in both, and in the first one all four flags are false.

The explosion of a spell projectile sends these beside the
[events of the spell](../magic/spell-hit-events.md).

An explosion with a cause also passes it to every movable object it hits.

Example: a trap with the player as its cause shoots a fireball at a guard. The guard's scripts get
one `OnHit` with the player and one with None.

### Falloff example

Damage 50, a final radius of 200 units, an object 100 units away. The falloff is
`1 - 0.25 = 0.75`, so a barrel there takes 37.5 destruction damage.

## Knockdown

The `EXPL` flags give three modes. Every mode needs a falloff above 0.15.

| Flags | Knocks down |
| --- | --- |
| Knock Down Always (`0x4`) | Always |
| Knock Down By Formula (`0x8`) | By the formula below |
| Both | Always, but never the player |

The formula only runs when the actor lives through the hit:

1. Knocked down when the damage is more than 75 percent of its base health.
2. Else, when the damage is more than 50 percent of its current health, a roll decides. The chance
   is `damage x 0.3 / 50`, at most 0.25.

Example: damage 30 on an actor with base health 200 and current health 50. 15 percent of the base
is not above 75. 60 percent of the current health is above 50. The chance is `9 / 50 = 0.18`.

A dead or ragdolled actor gets the push instead. Which actors can be knocked down, and what a
race with No Knockdowns gets instead, is the same as for an attack's knockdown
([attack data](attack-data.md#knockdown)).

## Push

The push is on the [impulses](../physics/impulses.md#explosions) page. More rules:

- The push comes one update after the damage.
- With the `EXPL` flag Push Explosion Source Ref Only (`0x20`), only the bodies of the source
  reference are pushed.
- A living actor that walks on a character controller is not pushed.

## What it leaves

- **Placed object.** A new reference of the `EXPL` placed object is made at the explosion's
  position and rotation, in the same cell. It is made at creation, before the model loads. A
  `DEBR` placed object becomes a plain reference and throws no debris.
- **Blame.** The placed object belongs to nobody. It takes the explosion's cause actor, the actor
  to blame, and only when the explosion has one at creation: the actor who owns the explosion, or
  the cause of the object that owns it. The shooter owns a projectile's explosion. An explosion
  made with `PlaceAtMe` has no cause at creation, so its placed object gets none. A later
  `SetActorCause` on the explosion does not reach the placed object. When the placed object is a
  hazard, the cause actor becomes its owner and casts its spell.
- **Vertical offset.** When a magic effect places its explosion on an actor, the explosion's
  height is the actor's height times the `EXPL` vertical offset multiplier, above the actor's
  feet.
- **Water.** An explosion whose centre is lower than the water height minus a tenth of its radius
  makes a splash. The splash size is the radius divided by 250.
- **Chain.** The Chain flag (`0x80`) makes a chain explosion. A chain explosion skips the spell's
  area target search. 2 `Skyrim.esm` explosions set it.
- **Noise.** An explosion with damage above 0 that hits an actor makes a noise at that actor at the
  `EXPL` sound level.

The spawn projectile does nothing: the game resolves its FormID at load and never reads it
again (explosion records). 7 `Skyrim.esm` explosions name
one, such as `ChainLightningMassExplosion` and `FireStormExplosion02`.

The game never attaches an `EXPL`'s scripts to a placed explosion: the reference start-up that
attaches record scripts does not run for explosions, so they get no `OnInit`, `OnLoad`, or other
event. No `EXPL` in the five masters has scripts.
