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
    H[Hit lands] --> V{Target in a state<br/>that takes reactions?}
    V -- no --> N[No reaction]
    V -- yes --> B{A bash?}
    B -- yes --> LR[Target performs Large Recoil, AAR2.<br/>No stagger]
    LR --> K
    B -- no --> S{Stagger magnitude above 0?}
    S -- no --> K
    S -- yes --> F{Player target, a ranged weapon,<br/>a forced hit, or a roll below 50?}
    F -- yes --> ST[Stagger]
    F -- no --> K
    ST --> K{Hit was blocked?}
    K -- no --> E[Done]
    K -- yes --> BH[Target performs Block Hit, AABH,<br/>and says a block line]
    BH --> M{Melee, attacker known,<br/>target alive?}
    M -- yes --> RC[Attacker performs Recoil, AARC]
    M -- no --> E
```

- A bash sets two hit flags. Every hit by an attacker whose attack state is "bash" gets the
  first one. It also gets the second one when the target is winding up or swinging an attack
  of its own at that moment. The second flag gives the Large Recoil, and such a hit never
  staggers. A shield bash, a weapon bash, and a power bash are the same here.
- A hit with a magnitude above 0 always staggers, with no roll, in these cases:
  - the target is the player and `bPlayerAlwaysStaggered` is on, which it is;
  - the hit has the first "blocked" flag;
  - the hit is a bash on a target that is not starting an attack (the first bash flag alone);
  - the weapon is a bow, a staff, or a crossbow.
- That a power attack always staggers is not confirmed.
- Any other hit staggers on a roll: a whole number from 0 to 99 below `iStaggerAttackChance`, 50.
- The hit's critical flag shows the "critical strike" message, and its sneak attack flag the
  "sneak attack" message.
- A blocked bash does not make the basher recoil.
- How long a recoil or a block hit holds the actor was not found. A stagger marks the actor as
  staggered for at most `fStaggerMaxDuration`, 3 seconds.

## Stagger magnitude

The magnitude is worked out when the hit is made.

1. The weapon factor W: 1 for a shield, 0.5 for a two-handed sword or axe, a bow, or a crossbow,
   0.2 for any other weapon, and 1 with no weapon.
2. S = the attack data's stagger value, or 0 when it has none.
3. N = 0.5 + 0.01 × the attacker's `Block`.
4. M = the target's `Mass`.
5. The state factor K starts at 1. It is × 1.5 while the target recoils, × 1.5 while it runs, and
   × 0 while it blocks.
6. magnitude = max(0, N / M × K × W × S).

Example: an attacker with 40 `Block` bashes with a shield (W = 1, S = 1) at a running target of
`Mass` 1. N = 0.9, K = 1.5, so the magnitude is 1.35, cut to 1 when the stagger starts.

The rule reads no other stagger setting. `fStaggerBlockBase`, `fStaggerBlockMult`,
`fStaggerBlockingMult`, `fStaggerBlockAttackMult`, `fStaggerBlockAttackShieldBase`,
`fStaggerBlockAttackShieldMult`, `fStaggerMassOffsetBase`, `fStaggerMin`, and
`fStaggerPlayerMassMult` are in `Skyrim.esm`, but the game never reads them.

## Starting a stagger

1. The target needs 3D and an AI process, and must not be staggered already.
2. The perk entry points change the magnitude: first the attacker's, then the target's.
3. The magnitude is clamped to at most 1. At 0 or below, nothing happens.
4. The graph variable `staggerMagnitude` is set to it, and `staggerDirection` to the angle from the
   target's heading to the attacker, as a part of a full turn (0 to 1). With no attacker it is 0.
5. The target performs Stagger Start (`AAS1`). On success it is marked staggered, for at most 3
   seconds.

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

Example: a player under water at 0 breath takes drowning damage every frame, but sees the blur and
feels the rumble only once every 1.5 s.
