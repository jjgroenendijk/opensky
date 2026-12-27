---
type: Game Behaviour
title: Hit reactions
description: How the game decides whether a hit makes its target recoil, stagger, or block, how it works out
  the stagger's magnitude and direction, and the pain reaction to damage.
tags: [engine, combat, animation, behaviour-graph]
---

# Hit reactions

A hit can make its target recoil, stagger, or play a block reaction. The game picks the reaction
from the hit as a whole. It does not pick a reaction by the body part that was hit.

All values below are the ones that apply in play. Where `Skyrim.esm` overrides the program's
built-in default, the page gives the plugin value.

## No reaction by body part

Two game options, one for hit-location idles and one for staggers, are never read. So there is no
reaction idle per body part.

## Which reaction

```mermaid
flowchart TD
    H[Hit lands] --> V{Damage or limb damage above 0,<br/>target can react?}
    V -- no --> N[No reaction]
    V -- yes --> B{Bash on a target that<br/>starts an attack?}
    B -- yes --> LR[Target performs Large Recoil, AAR2.<br/>No stagger]
    LR --> K
    B -- no --> S{Stagger strength above 0?}
    S -- no --> K
    S -- yes --> F{Player target, a ranged weapon,<br/>a forced hit, or a roll below 50?}
    F -- yes --> ST[Stagger]
    F -- no --> K
    ST --> K{Blocked share above 0?}
    K -- no --> E[Done]
    K -- yes --> BH[Target performs Block Hit, AABH,<br/>and says a block line]
    BH --> M{Melee, not a bash, attacker known,<br/>target alive?}
    M -- yes --> RC[Attacker performs Recoil, AARC]
    M -- no --> E
```

The stagger and bash steps run only when all of these hold. A hit whose damage was brought to 0,
as in god mode, does nothing.

- The hit has damage above 0, or limb damage.
- The target has 3D, was alive before the hit, and is alive after it.
- The target is not in a kill move and not in any knock state.

### Bash flags

A bash sets two hit flags. Every hit by an attacker whose attack state is "bash" gets the first
one. It also gets the second one when the target is winding up or swinging an attack of its own at
that moment. The second flag gives the Large Recoil, and such a hit never staggers. A shield bash,
a weapon bash, and a power bash are the same here.

A bash on the player follows the same rules as a bash on an NPC:

| State of the player | Result |
| --- | --- |
| Winding up or swinging an attack | Large Recoil on the player. No stagger |
| Blocking, and the bash comes from the front | No stagger. Block Hit, and the block costs stamina as usual |
| Anything else | Stagger, without a roll, by the bash formula |

The basher never plays a recoil, even when the bash was blocked. No rule breaks the block: a
blocked bash leaves the block up. An unblocked bash stops the target's own action only because the
stagger or recoil animation replaces it. The only camera effect is the flash and rumble of a
[weapon hit](#the-flash-of-a-weapon-hit).

### The blocked flag

The hit's first "blocked" flag is set when the target's animation graph says "blocking" and the hit
[can be blocked](melee-damage.md#what-a-block-needs): a melee hit from its front, or an arrow that
strikes the body of the shield. The flag does not
depend on the share that was blocked. Block Hit and the attacker's recoil do not use it: they need
a blocked share above 0. So one hit can stagger the target and then make it play Block Hit.

### When the roll is skipped

- A hit with a strength above 0 always staggers, with no roll, in these cases:
  - the target is the player and `bPlayerAlwaysStaggered` is on, which it is;
  - the hit has the first "blocked" flag;
  - the hit is a bash on a target that is not starting an attack (the first bash flag alone);
  - the weapon is a bow, a staff, or a crossbow.
- A power attack has no rule of its own.
- Any other hit staggers on a roll: a whole number from 0 to 99 below `iStaggerAttackChance`, 50.
- The hit's critical flag shows the "critical strike" message, and its sneak attack flag the
  "sneak attack" message.
- A recoil ends at the animation event `recoilStop`, so the clip decides how long it lasts. How long
  a block hit holds the actor was not found.

## Stagger magnitude

The strength is worked out when the hit is made. A bash has its own formula.

### A normal hit

This covers melee, arrows, and bolts.

```text
A = weapon stagger value x stagger value of the attack data
m = target Mass, x 2.5 when the target is the player
strength = A / m - max(0, (m - 2.1) x 0.15)
```

- Bare hands use the stagger value of the game's `Unarmed` record, which is 0. So a punch, a claw, or
  a bite gives no normal stagger. A hit with no weapon at all uses 1. The attack data value is 0 when
  the attacker has no attack data, and 1 when there is no attacker.
- When m is 0, A is not divided.
- For a bow or a crossbow, the attacker's `BowStaggerBonus` is added.
- 2.5 is `fStaggerPlayerMassMult` and 2.1 is `fStaggerMassOffsetBase`.

When the target blocks and the strength is above 0, this is taken off:

```text
R = 0.001 x shield armour + 0.01 + 0.005 x target Block + 0.001 + max(0, (Mass - 2.1) x 0.15)
strength = max(0, strength - R)
```

- The settings are, in order, `fStaggerBlockAttackShieldMult`, `fStaggerBlockAttackShieldBase`,
  `fStaggerBlockMult`, and `fStaggerBlockBase`. The floor 0 is `fStaggerMin`.
- Without a shield, the "shield armour" is fixed by the kind of the blocking weapon: 5 for a
  dagger, 10 for another one-handed weapon, 15 for a two-handed one, 5 for a bow or crossbow. The
  weapon must be drawn, else it is 0.
- `Mass` is not multiplied for the player in R.

Example: a hit with weapon stagger 1 and attack stagger 1 on an NPC of `Mass` 1 has strength 1. The
NPC blocks with a shield of armour 20 and `Block` 40. R = 0.02 + 0.01 + 0.2 + 0.001 = 0.231. The
strength is 0.769, so the blocked hit staggers.

### A bash

1. The weapon factor W: 1 for a shield, 0.5 for a two-handed sword or axe, a bow, or a crossbow,
   0.2 for any other weapon, and 1 with no weapon.
2. S = the attack data's stagger value, or 0 when it has none.
3. N = 0.5 + 0.01 x the attacker's `Block`.
4. M = the target's `Mass`.
5. The state factor K starts at 1. It is x 1.5 while the target recoils, x 1.5 while it runs, and
   x 0 (`fStaggerBlockingMult`) while it blocks.
6. strength = max(0, N / M x K x W x S).

So a bash on a blocking target does not stagger.

A target runs when its present speed is high enough. The mode it is in and what it wants play no
part:

```text
running = speed >= walk speed + 0.825 x (run speed - walk speed)
```

The speeds are those of the target's present movement type, and 0.825 is (1 +
`fJogInterpolationBetweenWalkAndRun`) / 2, with the setting at 0.65 in `Skyrim.esm`. A sprint
counts, a walk toward its target does not, and an actor that stands with the run mode on does not.
The player and an NPC use the same test. Example: with walk 80 and run 370, a target runs from 319
units a second.

Example: an attacker with 40 `Block` bashes with a shield (W = 1, S = 1) at a running target of
`Mass` 1. N = 0.9, K = 1.5, so the strength is 1.35, cut to 1 when the stagger starts.

## Starting a stagger

1. The target needs 3D and an AI process, and must not be staggered already.
2. The perk entry points change the magnitude: first the attacker's, then the target's. This holds
   for melee, bashes, arrows, bolts, the stagger effect, a script's area stagger, and a pushed
   knockdown. With no attacker, only the target's counts.
3. The magnitude is clamped to at most 1. At 0 or below, nothing happens.
4. The graph variable `staggerMagnitude` is set to it, and `staggerDirection` to the angle from the
   target's heading to the attacker, as a part of a full turn (0 to 1). With no attacker it is 0.
5. The target performs Stagger Start (`AAS1`). On success it is marked staggered.

The mark ends at the first of these: the animation graph sends its event that ends the stagger,
`fStaggerMaxDuration` (3 seconds) passes, or the actor is reset. The limit ends only the mark, not
the animation. While the mark is set, a new stagger is refused, a shout cannot start, the actor
counts as not able to act, and the script condition that asks for a stagger is true.

## Pain reaction

Some damage starts a pain reaction on the hurt actor:

- drowning, without a spoken line;
- damaging water, whenever its damage x the frame seconds is above 0, even for a spared actor;
- a hard landing, when the fall damage is above 0;
- the start of a hostile magic effect that is not on an ability and has no "painless" flag.

No weapon hit starts one. A dying, dead, downed essential, or reanimated actor, an actor in any
knock state (ragdoll, down, getting up), and an actor not at full AI detail get none. Plain
bleedout and an unconscious actor still get one. Two reactions of one actor are at least
`fPainDelay` (1.5 s) apart; a reaction that passes this limit restarts the clock.

For the player a reaction:

- starts the image-space modifier `GetHit` (`IMAD` 0x162, a 0.25 s radial blur) at a constant
  strength of `fGetHitPainMult` (1.5), whatever the damage. It is skipped while VATS runs;
- runs the right, high-frequency controller motor at `fRumblePainStrength` (0.75) for
  `fRumblePainTime` (0.5 s), unless the game is paused or the controller vibration option is off.
  VATS does not skip it.

An NPC gets the same limit, but no flash and no rumble. It speaks its combat Hit line, except when
it drowns. In god mode the player still gets the flash from damaging water, while the health loss
is skipped.

### The flash of a weapon hit

A weapon hit starts no pain reaction, but it has its own flash and rumble, with no 1.5 second
limit.

| Hit | Screen flash | Rumble |
| --- | --- | --- |
| The player is hit by another actor, nothing blocked | `GetHit` at strength 1.5, centred on the attacker | Low-frequency motor, 0.75 for 0.3 s |
| The player is hit, any share blocked | `GetHit` at strength 1.5, centred on the screen | High-frequency motor, 0.5 for 0.3 s |
| The player hits another actor, without a projectile, nothing blocked | None | Low-frequency motor, 0.5 for 0.3 s |
| The same, any share blocked | None | High-frequency motor, 0.5 for 0.3 s |

The flash is skipped while VATS runs, which the kill camera uses. The rumble is skipped while a
menu pauses the game.

Example: a player under water at 0 breath takes drowning damage every frame, but sees the blur and
feels the rumble only once every 1.5 s.
