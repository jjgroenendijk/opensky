---
type: Game Behaviour
title: World effects
description: What the Spawn Hazard, Disarm, and Slow Time archetypes do, whom they refuse, and how they end.
tags: [engine, magic, effects, combat]
---

# World effects

Three [archetypes](archetypes.md) change the world around their target: Spawn Hazard, Disarm, and
Slow Time.

## Spawn Hazard

- The hazard appears at the target's position and stands upright. It needs a target in a cell. No
  other hazard near it stops it.
- Its creator is the caster. The hazard's count limit applies only when the creator is the player.
- A magnitude that is not 0 replaces the magnitude of every effect of the hazard's spell. With 0 the
  spell keeps its own. The magnitude never changes the radius, the lifetime, or the count limit.
- With the `HAZD` "inherit duration" flag, the lifetime is the longest effect duration of the casting
  spell. With "inherit radius", the radius is its largest effect area. A dual cast multiplies these
  inherited values when the "power affects" flags of the `MGEF` allow it.

| End of the effect | Hazard |
| --- | --- |
| It runs its full duration | Not touched: it lives its own lifetime |
| It ends early, by a dispel or a removal | [Ends](hazard-looks.md#the-end) |
| The target dies | The effect ends early, so the hazard ends. With the "No Death Dispel" flag both stay |

## Disarm

Only the weapon in the right hand can fall, staffs, bows, crossbows, and two-handed weapons included.
Nothing happens when:

- the weapon is not fully drawn, is a quest item, or has the "can't drop" flag, as bound and creature
  weapons do;
- the target is dead, has no AI processing, or is invulnerable: a ghost, the invulnerable flag, or the
  player in god mode;
- the target is essential, by its base or by an alias. A protected actor can be disarmed;
- the magnitude is below the target's level. The magnitude counts perks and dual casting. The shout
  has 12, 20, and 30;
- the source is not a shout, and the target is not attacking: drawing back, swinging, hitting,
  bashing, or drawing or holding a bow.

The order of steps:

1. The target staggers with size 1.0, and the effect gets a duration of 10 s.
2. Once the target is in its stagger, the weapon drops and the effect ends.
3. A target that does not stagger within 10 s keeps its weapon.

One weapon appears at the place and angle it had in the hand, with no extra push. The right hand is
then empty. A weapon, shield, or torch in the left hand is unequipped too, but stays in the
inventory. A disarm by the player counts in "Weapons Disarmed". The player can be disarmed, and then
sees `sPlayerDisarmedMessage`.

The NPC chooses its combat equipment again. After 0.5 s it can also look for a weapon on the ground:

- For the first 2 s it searches 512 to 2,048 units, and a near enemy does not stop the search.
- It takes the best free weapon that scores at least 1.5 times its current one, walks there, and plays
  the pick-up. This can be its own weapon.
- It needs the race flag "Can Pickup Items", a race that uses equipment, and Confidence above 0. It
  must not be fleeing.
- It waits 5 s after a failed search, and 15 s after a successful one.

## Slow Time

The world runs at the effect's magnitude. The player runs at `fVATSPlayerMagicTimeSlowdownMult` (0.6
in `Skyrim.esm`), changed by perk entry point 70 (Mod Player Magic Slowdown). Quick Reflexes sets it
to 1. The player's speed relative to the world is share / magnitude, with no limit: at magnitude 0.8
and share 0.6 the player is slower than the world.

| Effect | Its clock |
| --- | --- |
| Any effect on another actor | The slowed world |
| Any effect on the player | Real time × share. A 60 s potion lasts 100 s |
| Slow Time itself | The player's clock, but its duration is multiplied once, at the start, by share / magnitude |

Example: magnitude 0.3, duration 8 s, share 0.6. The duration becomes 16 s of player time, which is
26.7 real seconds.

The game holds one value for the world. A second Slow Time replaces the first, and the two do not
multiply. When any of them ends, time goes back to normal, even while another still runs. A magnitude
of 0 or less gives normal speed. No test was found that the effect must be on the player.
