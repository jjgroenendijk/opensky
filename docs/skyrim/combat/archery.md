---
type: Game Behaviour
title: Archery
description: "How the game draws a bow and looses an arrow on the behavior graph events, the attack state, bow damage and the draw curve, the arrow limit, bow zoom, and how an NPC archer aims and shoots."
tags: [engine, combat, archery, behavior-graph, weapons]
---

# Archery

This page covers a bow shot, from the held mouse button to the arrow standing in a wall. It shares
the attack button, the graph event queue, and the impact chain with
[melee combat](melee.md). The arrow's flight is on the
[projectiles](projectiles.md) page.

## The graph decides

The game raises `bowAttackStart` when the attack button goes down and `attackRelease` when it
comes up. `1hm_behavior.hkx` leaves `Bow_Ready_State` for `Bow_AttackState` only on
`bowAttackStart`. `bowDrawStart` is an event the draw clip fires back; the Creation Kit list of
animation events shows it among the events of a shot (<https://ck.uesp.net/wiki/Animation_Events>).

The game does not decide that a draw began, how long it takes to reach full, or which frame the
arrow leaves the string. The graph decides all three and fires events back. `arrowRelease` is the
one frame an arrow comes into existence.

One thing is timed: how long the button was held. The draw power depends on exactly that.
It measures the player's input, not the animation. The graph still decides when the arrow leaves.
The hold time only decides how hard.

## Graph names

Every name comes from the behavior census over the install. Each is declared by the third-person
`0_master.hkx`, and also by `1hm_behavior.hkx`, `horsebehavior.hkx`, and the
`_1stperson` copies of both. Vanilla's capitalization is kept.

| Raised by the game | Meaning |
| --- | --- |
| `bowAttackStart` | Start drawing. With a melee weapon, the same press raises `attackStart` |
| `attackRelease` | Loose. Shared with melee's held power attack: the same button coming up |

| Fired back by the graph | Meaning |
| --- | --- |
| `arrowAttach` | The nock: an arrow is now in the draw hand |
| `BowDraw` | The draw animation's own mark |
| `bowDrawn` | Full draw reached |
| `arrowRelease` | The spawn frame: the arrow leaves the string |
| `arrowDetach` | The arrow leaves the hand |
| `BowRelease` | The release animation's mark |
| `bowReset` | The draw collapsed on its own. An NPC archer's graph fires it as each shot ends; no transition takes it |
| `bowDrawStart` | The draw clip's own mark, fired back after `bowAttackStart` |

The game never writes `bBowDrawn`: only the Dawnguard idle `CrossbowReleaseDuringReload` reads it,
as a condition. `bowZoom` is not written either, and no graph on the install reads it. The game does
not write `bAimActive`, but it reads it: the aim parts of `1hm_behavior.hkx` and `magicbehavior.hkx`
set it, and while it is true the game takes the aim pitch from the graph. `bowZoomAmt` is written in each frame: `1hm_behavior.hkx` uses it as the weight of the zoom
layer ([field of view](../camera/field-of-view.md#the-bow-zoom)).

The crossbow release clips carry `bowZoomStop` right after `arrowRelease`. It ends the bow zoom
(below).

## Crossbows

A crossbow is a `WEAP` with `DNAM` animation type crossbow. It raises `crossbowAttackStart`
instead of `bowAttackStart`; `1hm_behavior.hkx` enters `CrossBowDraw` on it. Stepping that graph
shows what happens next:

- `crossbowAttackStart` fires `BowDraw` and `bowDrawn` in the same step, so a crossbow has no draw
  time. A bolt always leaves at full draw: full damage and full launch speed.
- `attackRelease` fires `arrowRelease`, then the reload sounds. The graph enters
  `CrossBow_ReloadState` on `reloadStart` and leaves it on `reloadStop`. Both come from the clips,
  so the game raises no reload event, and a press during the reload starts no new draw.

A crossbow fires only bolts, and a bow only arrows. A bolt is an `AMMO` without the Non-Bolt flag
(`DATA` flags bit `0x04`). The choice is otherwise the same as for arrows: the equipped one, else
the first carried one. An NPC with a crossbow picks bolts the same way. A bolt that hits counts
as a crossbow blow for the strike rules.

In the game a bolt tilts up 1 degree in first person and 2.5 degrees in third person, the same as
an arrow in third person. The [auto-aim turn](assist.md#turning-the-projectile) can take part of that
tilt back. An arrow starts at the `WEAPON` node and a bolt at the right hand's magic node
([where the shot starts](assist.md#where-the-shot-starts)). A sneak attack with a crossbow doubles
the damage, as with a bow. The Dawnguard perk `DLC1EnchancedCrossbowArmorPiercingPerk` halves the
target's armour rating through Mod Target Damage Resistance, when the crossbow has the keyword
`DLC1CrossbowIsEnhanced`. No reload time rule outside the behaviour graph was found.

## The game's attack state

The game keeps its own attack state beside the graph, which the condition `GetAttackState`
reads. An event sent into the graph or a mark fired by it moves the state:

```mermaid
stateDiagram-v2
    [*] --> Drawing: bowAttackStart or crossbowAttackStart sent (8)
    Drawing --> Nocked: arrowAttach, with ammunition (9)
    Nocked --> Drawn: bowDrawn (10)
    Drawn --> Releasing: attackRelease sent, or BowRelease (11)
    Releasing --> Released: arrowRelease (12), the arrow leaves
    Released --> [*]: arrowDetach (0)
```

- `arrowAttach` needs a bow with arrows or a crossbow with bolts, and attaches the arrow model.
- `bowDrawn` sets 10 from any state, and `BowRelease` sets 11 from any state. `attackRelease` sets
  11 only from 10.
- `arrowRelease` needs a bow or crossbow and a state of 9 or more. It launches the projectile,
  removes one ammunition, and takes charge from an enchanted weapon if enough is left. With no
  `arrowRelease` from the graph there is no arrow.
- `arrowDetach` needs a state of 9 or more and removes the arrow model.

## Damage

UESP "Skyrim:Archery", Detailed Bow Comparison, gives the combination:

```text
(bow damage + arrow damage) / time
```

So a shot's base damage is the `WEAP` damage plus the `AMMO` damage. At the launch the game works out

```text
launch = ((bow + ammo) * fDamageWeaponMult + tempering) * skill / projectile count * draw power
```

- The projectile count is the `WEAP` `DNAM` number of projectiles for each shot. A shot launches that
  many, each with its share of the damage. Every weapon of the install has 1.
- MeleeDamage and the attack data's damage multiplier take no part.
- The [draw power](#draw-time-and-draw-power) counts only for the player's bow. A crossbow and every
  shot of an NPC use 1.

This number is fixed when the arrow leaves. The rest happens at the hit, in the [order of every
weapon hit](melee-damage.md#the-order-of-the-terms) from the reference scale on, without the power
attack step. So a weak draw still adds the full critical damage. The block counts only when the arrow
strikes the shield; an arrow that strikes the body is never blocked.

Example: a fully drawn sneak shot with a critical hit, at Archery 40, with a Long Bow (6, `CRDT` 3)
and an Iron Arrow (8), against armour that stops 20 %. The launch is `14 * 1.2 = 16.8`, the sneak
attack makes it 33.6, the critical hit 36.6, and the armour `36.6 * 0.8 = 29.28`. At the weakest draw,
0.35, it is `(5.88 * 2 + 3) * 0.8 = 11.81`.

## Draw time and draw power

UESP "Skyrim:Archery", Draw Time and Damage Dealt, describes the draw in frames of 1/60 s, with a
step at 35%. The game has no step. It counts seconds:

- The hold time is the seconds the attack button was down, from press to release. It is not read
  from the animation.
- The speed is the `WEAP` `DNAM` speed x the shooter's `WeaponSpeedMult` actor value. An actor value
  of 0 or less counts as 1. A final speed of 0 or less also counts as 1. The draw power reads the
  actor value, not the graph variable of the same name.

```text
elapsed  = hold time - 0.8
full     = 0.8667 / speed
power    = 0.35                                  if elapsed <= 0
power    = min(1, 0.35 + 0.65 x elapsed / full)  otherwise
velocity = 0.2 + 0.8 x (power - 0.35) / 0.65
```

There is no jump and no rounding. The numbers are built into the game, and no master changes them.

| Speed | Hold time | Power |
| --- | --- | --- |
| 1 | 0.8 s | 0.35 |
| 1 | 1.3 s | 0.725 |
| 1 | 1.667 s | 1 |
| 0.5 | 1.667 s | 0.675 |

The power changes three things:

- The arrow's weapon damage is multiplied by it, right after the skill ([damage](#damage)).
- The launch speed is multiplied by `velocity`. At a power of 0.725 that is 0.66 of the `PROJ`
  speed. So a quick shot is slower and drops more, as well as hitting softer.
- The player's bow kill camera needs a power of 0.8 or more.

A weak shot also falls faster. Its gravity is `fArrowWeakGravity` (1.75) less
(1.75 − the `PROJ` gravity) x the power. Example: a power of 0.35 with a `PROJ` gravity of 0.3 gives
1.75 − 1.45 x 0.35 = 1.2425. The result replaces the `PROJ` gravity.

Only the player's bow has a draw power. Crossbows, spells, all NPC shots, and a shot shown by the
kill camera use 1. The game remembers each press. At launch it takes the oldest press that was
released in the last 0.867 s. With no such press, the hold time is 0 and the power is 0.35.

## Arrow limit

The limit is UESP's: "Only 15 missed arrows or bolts can be present at once, once a 16th has been
fired the first one fired will despawn." It counts every stuck arrow, not only misses. An actor
shows at most 3, and a bolt sits 5 units deep instead of 20
([projectiles](projectiles.md#pick-up-bounce-and-stick-in-the-game)). A stuck arrow is a
placed `AMMO`, so the player takes it back with Take, or Steal where the item rules make it a theft.

## Bow zoom

UESP says that with the Eagle Eye perk, "pressing Block while aiming will zoom in your view", that
the zoom drains stamina, and that it cannot start under the Slow Time shout
(<https://en.uesp.net/wiki/Skyrim:Archery>, <https://en.uesp.net/wiki/Skyrim:Eagle_Eye>). The perk
records give the numbers:

| Effect in the `PERK` | Entry point | Value | What it does |
| --- | --- | --- | --- |
| Eagle Eye | `Mod Bow Zoom` (20) | set 0.6 | How strong [the zoom of the view](../camera/field-of-view.md#the-bow-zoom) is; 0 is no zoom |
| Eagle Eye | `Mod Power Attack Stamina` (27), bow only | set 10 | Stamina drained per second while zoomed. The entry point starts from `fBowZoomStaminaDrainMult`, 0 in the install |
| Steady Hand | `Bow Speed Bonus` actor value (78) | -0.5, then -0.25 more | The world and the player run at this speed while zoomed: 0.5 at rank 1, 0.25 at rank 2 |

`Bow Speed Bonus` starts at `fDefaultBowSpeedBonus`, 1. The perk text says time slows by 25% and
50%, but UESP notes that the real slowdown is 50% and 75%, which is what the records give
(<https://en.uesp.net/wiki/Skyrim:Archery>, Bugs). The zoom starts when block is held, a
shot is nocked or drawn, `Mod Bow Zoom` gives more than 0, and the player has stamina. It ends
when one of these stops. It also ends on `bowZoomStop`, and then waits until block comes up.

While zoomed, stamina regeneration stays paused, and the pause lasts `fBowZoomStaminaRegenDelay`
after the zoom ends. Skyrim.esm does not set this setting; the Creation Kit default is 3 seconds
(<https://ck.uesp.net/wiki/Category:Settings>). The drain itself is stamina damage, whose own pause
(`fDamagedStaminaRegenDelay`, 0.5 s) is shorter and so never decides.

## NPC archers

An NPC with a bow equipped stands off and shoots instead of closing to melee reach.

### How the game plays one shot

The combat AI performs actions, the Action default objects, and the idle tree in the masters turns
each action into a graph event. The program itself sends no bow event:

| Action | Idle | Event sent | Conditions |
| --- | --- | --- | --- |
| Right attack | `BowAttack` (`Skyrim.esm`) | `bowAttackStart` | `GetEquippedItemType` left = 7, `GetAttackState` not 10 and not 11 |
| Right attack | `CrossBowAttack` and a dwarven copy (`Dawnguard.esm`, under `NonMountedCombatRight`) | `crossbowAttackStart` | `GetEquippedItemType` left = 12, the same attack states |
| Right attack, mounted | `BowAttackRight` | `bowAttackStart` | |
| Right release | `CrossbowReleaseDuringReload` (`Dawnguard.esm`) | `bowEnd` | `GetWeaponAnimType` = 12, `GetAttackState` = 8, `bBowDrawn` = 0 |
| Right release | `RightAttackRelease` | `attackRelease` | `GetAttackState` = 1, or `GetWeaponAnimType` 7 or 12 |
| Right interrupt | `InterruptRight` | `MRh_Equipped_Event` | None |

So a crossbow shot needs Dawnguard. Only `magicbehavior.hkx` has a transition on
`MRh_Equipped_Event`; `0_master.hkx` and `1hm_behavior.hkx` have none, so a bow graph ignores the
interrupt. A failed action ends that attempt.

The archer decides to shoot in this order:

1. It rolls the [chance to shoot](#range-and-timing). This happens in each pass, about every 0.25 s,
   before the tests below.
2. The actor can attack.
3. The target was seen in the last 3 s, or it is known and in sight now.
4. The distance from the launch point to the aim point, both predicted, is below the weapon's range
   plus both radii.
5. It draws.

There is no test of the facing, the movement, or a clear line before the draw. After a failed roll
or test it waits 0.25 s and rolls again. A stagger breaks the draw off: the arrow is not shot, and
the draw starts again after a new roll.

The release can only come at full draw, `GetAttackState` 10, which the graph's `bowDrawn` sets.
`attackRelease` goes into the graph when the archer decides; the arrow leaves later, on the graph's
`arrowRelease` ([the shot state machine](#the-games-attack-state)). The attack is over when the
state returns to 0. The game writes no graph variable during a shot.

The windup of a shot is therefore timed by the graph: the draw clip up to `bowDrawn`, then the
hold, then the release clip up to `arrowRelease`.

### The aim

The aim follows these rules:

1. **Lead.** The aim starts from a [body point](#body-points) of the target. Flight time is distance
   divided by the projectile speed, and the aim moves by the target's velocity times that time. This
   repeats up to 10 times and stops once the flight time changes by less than 0.05 s. There is no
   lead under 1 unit or over 8192 units. The target's velocity is its movement over the last combat
   step.
2. **Noise.** Each axis of the aim point moves by a random amount up to ± variance × 16 units. The
   variance is 0.9. Both are program defaults with no record in the masters.
3. **Arc.** The launch solves the low ballistic arc for the projectile's speed and gravity, so no
   archery tilt-up is added. A point out of range is shot at 45 degrees.
4. **Spread.** The shot leaves the aim line by up to `fBowNPCSpreadAngle` × clamp((100 − Archery) /
   100, 0, 1) degrees. The setting defaults to 5 in the program, and `Skyrim.esm` sets 4. The angle
   is uniform from 0 to that maximum, not uniform over the cone's area, so shots cluster near the
   centre. The direction around the line is uniform. The sine part goes to pitch and the cosine part
   to heading. Example: an NPC with Archery 40 shoots within 4 × 0.6 = 2.4 degrees of its aim. At
   Archery 100 there is no spread.

### Range and timing

How an NPC archer picks its range and its shots. Each value is a game
setting that the masters do not override.

- **Longest shot.** The ballistic range of the shot, speed² ÷ (gravity × world gravity), times
  `fCombatProjectileMaxRangeMult` (0.9), at most `fCombatMaximumProjectileRange` (4096).
- **Minimum range.** A longest shot past `fCombatRangedDistance` (1024) makes the weapon ranged.
  Its minimum range is then `fCombatRangedMinimumRange` (256), and at least the explosion radius.
  The minimum stays between 0 and the longest shot less 256. The 1024 is only this test; the archer
  does not try to stand there.
- **Preferred distance.** From the combat style: x is the defensive less the offensive multiplier.
  At x ≤ 0 the distance is Min + (Mid − Min) × (x + 1); above 0 it is Mid + (Max − Mid) × x. Min,
  Mid, and Max are `fCombatMaximumOptimalRangeMin`, `Mid`, and `Max` (1024, 1280, 1536).
- Both actors' radii are added to the minimum and the preferred distance.
- **Where it stands.** It does not move while the target is between the minimum less
  `fCombatOptimalRangeMinBufferDistance` (256) and the preferred distance plus
  `fCombatOptimalRangeMaxBufferDistance` (512), at most the longest shot. Farther away, it walks
  to the preferred distance. Closer, it steps back to the minimum range. The
  [ranged movement](ranged-movement.md) page gives the whole loop with cover, attack locations, the
  strafe, and the 20 degree rule (`fCombatMaintainOptimalDistanceMaxAngle`). The back-off below
  `fCombatBackoffMinDistanceMult` (0.75) belongs to
  [melee movement](../formats/combat-style.md#close-range-movement), and no archer uses it.
- **Chance to shoot.** base = `fCombatRangedAttackChanceMin` (0.05) + (`Max` (1) − 0.05) × the
  style's offensive multiplier. To that adds `fCombatRangedAttackChanceLastAttackBonus` (0.5) × base
  × min(t ÷ `fCombatRangedAttackChanceLastAttackBonusTime` (10), 1), where t is the time since its
  last attack, counted from the release of the arrow. Distance and line of sight play no part.
  Example: offense 0.5 gives a base of 0.525, and 0.7875 once 10 seconds have passed.
- **Hold at full draw.** A random time from `fCombatRangedAttackHoldTimeAbsoluteMin` (0.1) up to
  1.5 − 1.25 × the offensive multiplier. The 1.5 is `fCombatRangedAttackHoldTimeMax`, and the 1.25
  is that value less `fCombatRangedAttackHoldTimeMin` (0.25). Within
  `fCombatRangedAttackHoldTimeMinDistance` (256) plus both radii, the offense counts as 1. When the
  target is the player and the style's group offensive multiplier is below 1, the offense is scaled
  down by the number of the player's attackers. The hold is picked at the first update after full
  draw, and counts from then.
- **Release.** Once the hold has passed, the archer releases when two checks pass. The aim must lie
  within 15 degrees to each side of the launch direction, which is
  `fCombatRangedProjectileFiringArc` (30 degrees) in all. And the arrow's path to the aim point must
  be clear: a hit on the target is fine, and an ally in the way blocks it. Either check failing, or
  a failed release, tries again 0.25 s later. That time is fixed, not a setting. So an archer whose
  target leaves the arc, goes out of range, or is lost stays at full draw. A line blocked for more
  than 1.5 s starts the search for an [attack location](ranged-movement.md#find-an-attack-location).
- **Longest hold.** More than `fCombatRangedAttackMaximumHoldTime` (10 s) after full draw, facing or
  not, the archer interrupts its attack. The same interrupt follows when its ranged behaviour ends
  or aborts during the draw. The interrupt reaches no bow state of the vanilla graphs (below), so
  the archer stays at full draw, picks a new hold, and starts a new 10 seconds.
- The aim updates every `fCombatAimProjectileUpdateTime` (0.25 s).
- `fCombatProjectileMaxRangeOptimalMult` (0.85) and `fCombatRangedStandoffTimer` (6) exist as
  settings, but nothing reads them.

The lead and the noise above also hold for spells: a fire-and-forget spell has a variance of 0.5,
and a concentration spell 0.

The aim point replaces the launch direction only when the `PROJ` lacks the No Combat Aim Correction
flag (`0x400`). With the flag, the shot keeps the direction the shooter's own aim gave it. Both
weapon shots and spells check the flag. More rules of the aim point:

- A beam or a flame projectile has infinite speed for the aim, so it gets no lead.
- The aim plans a lobber's arc with gravity 1 times world gravity, whatever its `PROJ` gravity says.
  Every other kind uses its `PROJ` gravity.
- With gravity, the flight time for the lead is the horizontal distance divided by the speed times
  the cosine of the launch angle, not the straight distance divided by the speed.
- The explosion radius for the aim is the larger of the `PROJ` explosion's radius and the spell's
  area times 22. Above `fCombatAimProjectileGroundMinRadius` (128), and while the line of fire
  is not blocked, the aim point is the lower body point.
- The noise also moves the point toward a second [body point](#body-points), by a random share (0 to
  1) of the variance times the gap between the two points. This step is left out for a large blast,
  and when the last check of the target had no clear line.

### The line of fire

The line is tested each time the shot asks whether it may fire, so also while it is held, and only
after the angle test passed. The path runs from the start point of the shot to the aim point:

- With gravity it is the arc, cut into 4 straight pieces of equal horizontal length. The drop is 0.5
  × gravity × (horizontal distance / (speed × cos pitch))². Without gravity it is one straight line.
- A ball with the projectile's collision radius moves along it. Below a radius of 5 a thin ray is
  tested too. The projectile's own collision layers count, without triggers, traps, zones, and wards.

The first hit decides:

| First hit | Line |
| --- | --- |
| Nothing, or the target | Clear |
| Another actor that is also a target of the shooter's combat group | Clear |
| Any other actor | Blocked |
| The world or an object, no blast | Blocked |
| The world or an object, with a blast | Clear when the hit point is nearer to the aim point than the blast radius, and a ray from just before it to the target's middle is free |

The blast radius is the explosion radius for the aim, above. A line that is blocked for more than
1.5 s without a break sets the blocked state, and one clear test ends it. The state belongs to one
shot, and each new shot starts without it. A change of target does not reset it.

### Body points

The upper, middle, and lower points, and which one an NPC aims at, are on [body
points](../ai/body-points.md#the-aim-point-of-an-npc). The second point of the noise is the upper or
the lower one, at even odds, from the middle. From the other two it is the middle.

### Ammunition

An NPC needs one matching arrow or bolt to choose the bow. After that its arrows do not run out. It
uses arrows up in two cases only: it is the player's teammate and the weapon is a playable one, or
the weapon has the flag "NPCs use ammo", which no vanilla weapon has. With none left it equips other
matching ammunition. Without any, the bow is no longer a [choice](equipment.md), so the NPC takes
another weapon or picks up ammunition nearby.

### Player and AI shots

The player's shots get no spread. The game also skips the spread under an "exact aim" flag of the
AI; what sets it was not found.
