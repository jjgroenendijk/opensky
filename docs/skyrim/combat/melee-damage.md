---
type: Game Behaviour
title: Melee damage and blocking
description: The order of the terms of a weapon hit, from the weapon and the skill to armour and the
  block, with the formulas for bare hands, critical hits, sneak attacks, and the blocked fraction.
tags: [engine, combat, melee, damage, gmst, perks]
---

# Melee damage and blocking

A landed [melee](melee.md) or [archery](archery.md) hit starts from the `WEAP` `DATA` base damage.
This page covers every term between that number and the health the target loses.

## The order of the terms

1. The weapon term, below.
2. Times the attacker's reference scale. This is the scale of the placed reference alone, the one
   `SetScale` changes. The heights of the `NPC_` and `RACE` records are not in it, so it is not the
   number `GetScale` returns.
3. A power attack only: the `Mod Power Attack Damage` perks.
4. The `Calculate Weapon Damage` perks.
5. The attacker's `Mod Attack Damage` perks, then the target's `Mod Incoming Damage` perks.
6. Times the sneak attack factor.
7. Plus the critical damage.
8. Times the kill move factor.
9. Times the attacker's `AttackDamageMult` actor value (154), 1 by default. UESP "Skyrim Mod:Actor
   Value Indices" says it scales "all physical damage from weapons, fists, and bashing".
10. Times `1 - armour`, then the weapon resist, then times `1 - blocked`.

The [difficulty](difficulty.md) comes last. Each perk entry point takes the whole running number, so
a perk that adds 5 adds it to the finished term, not to the weapon's base damage
([perk entry points](../progression/perk-entry-points.md)). These rules are the same for the player,
NPCs, and creatures.

### The weapon term

```text
weapon     = ((base + ammo) * fDamageWeaponMult + tempering) * skill * ATKD + MeleeDamage
bare hands = UnarmedDamage * ATKD
```

- `fDamageWeaponMult` is 1. `ATKD` is the attack's damage multiplier ([attack
  data](attack-data.md)). It does not scale MeleeDamage (actor value 34).
- A power attack is twice as strong because its `ATKD` multiplier is 2, and for no other reason. The
  game reads `fPowerAttackDefaultBonus` nowhere.
- Bare hands are a hit with no weapon in the hand: fists, claws, and bites. UnarmedDamage is actor
  value 35. The skill, tempering, and MeleeDamage take no part. Gauntlets do nothing on their own; a
  perk such as Fists of Steel raises the actor value.
- An empty left hand counts as the weapon of the right hand when that weapon needs both hands: a
  two-handed sword or axe, a bow, or a crossbow.
- A weapon record of the hand-to-hand type adds UnarmedDamage in place of MeleeDamage. The game's own
  `Unarmed` record counts as bare hands.
- A bow, a crossbow, and a staff add neither value. Their term is on the
  [archery](archery.md#damage) page.

Skill. UESP "Skyrim:Weapons" gives the player's factor as `1 + skill / 200`. This is
`1 + (fDamagePCSkillMax - 1) * skill / 100` with the install's 1.5. The skill is One-Handed,
Two-Handed, or Archery for the weapon's family. An NPC's factor runs from `fDamageSkillMin` (1) to
`fDamageSkillMax` (3) in the same way.

| Hit, with no perks | Damage before armour |
| --- | --- |
| A wolf's bite, UnarmedDamage 5 | 5 |
| A wolf's forward power attack, `ATKD` 1.5 | 7.5 |
| A Nord's punch, UnarmedDamage 4 | 4 |
| A Nord's power punch, `ATKD` 2 | 8 |
| An Iron Sword (7) at One-Handed 20 | 7.7 |
| The same sword's power attack, `ATKD` 2 | 15.4 |

### Fortify effects

The game does not read the fortify actor values in a hit. Two perks do, as `Mod Attack Damage`
entries:

- `PerkSkillBoosts` multiplies by `1 + Modifier / 100`, with the One-Handed, Two-Handed, or Marksman
  Modifier. Enchantments raise these values.
- `AlchemySkillBoosts` multiplies by `1 + Power Modifier / 100`, with the Power Modifier of the same
  skills. Potions raise these values.

So they scale MeleeDamage too, but not the critical damage. The conditions of the perks have some
surprising results:

- The one-handed entries want a sword, war axe, or mace keyword. A dagger gets no bonus.
- The Marksman Modifier wants the bow keyword. The Marksman Power Modifier has no condition, so a
  marksman potion raises every hit, bare hands included.
- The player and 160 character presets have `PerkSkillBoosts`, and only the player has
  `AlchemySkillBoosts`. For any other NPC, these actor values do nothing.

Why the magnitudes are percentage points is on the [magic](../magic/active-effects.md) page. A hit
from an enchanted weapon also casts the enchantment on the target and uses charge.

### Critical hits

```text
chance in percent = CritChance * CRDT percent multiplier * condition
condition         = 0.2 for a melee weapon, 1 for bare hands, an arrow, or a bolt
```

The `Calculate My Critical Hit Chance` perks change the chance, then the target's own perks at entry
point 17, which no perk of the install uses. The roll has steps of 0.1 percent. Many weapons, such as
the Iron Sword, have a `CRDT` multiplier of 0, so only a perk gives them a chance. For bare hands and
a bash the multiplier is 1.

The critical damage of a weapon is its `CRDT` damage. Bare hands have no `CRDT`; theirs is
`fCombatUnarmedCritDamageMult` (1) times the running number after the sneak factor. Both go through
the `Calculate My Critical Hit Damage` perks. The result is added after the sneak factor, so the
skill, the `ATKD` multiplier, the fortify effects, and the sneak factor do not scale a weapon's
critical damage. The kill move factor, `AttackDamageMult`, armour, and the block do. A bash can roll
a critical hit and shows its message, but adds no critical damage.

Example: a Nord's critical punch does 4 + 4 = 8, and a critical power punch 8 + 8 = 16.

When the player lands a critical hit on a living actor, melee or arrow, the HUD shows
`sCriticalStrike` and the actor's name: "Critical Strike on Bandit". The game also plays the
`UISneakAttack` sound with it. An NPC's critical hit has no sound of its own.

### Sneak attacks

UESP "Skyrim:Sneak": a hit on a target that has not detected the attacker multiplies by the weapon
family's setting. Only the player's hits get this factor.

| Weapon | Setting | Install |
| --- | --- | --- |
| Sword, axe, mace, dagger | `fCombatSneak1H*Mult` | 3 |
| Greatsword | `fCombatSneak2HSwordMult` | 2 |
| Battleaxe, warhammer | `fCombatSneak2HAxeMult` | 2 |
| Unarmed | `fCombatSneakHandMult` | 2 |
| Bow, crossbow | One each, not set in `Skyrim.esm` | 2 |
| Any bash | None | 1 |

Nothing reads `fDamageSneakAttackMult` or `fCombatSneakAttackBonusMult`. A target that is already
fighting the player is never surprised. The `Mod Sneak Attack Mult` perks, such as Backstab, change
the factor.

A landed sneak attack gives Sneak experience: `fSneakAttackSkillUsageMelee` (30) for a melee hit.
UESP "Skyrim:Sneak" says "Melee sneak attacks give 12x as much as ranged sneak attacks": the ranged
amount is 2.5, a value of the program. The HUD shows
`sSuccessfulSneakAttackMain`, the multiplier with one decimal, and `sSuccessfulSneakAttackEnd`:
"Sneak attack for 3.0X damage!".

## The block formula

```text
S       = fArmorRatingBase + (fArmorRatingMax - fArmorRatingBase) * Block / 100
shield  = (S + ShieldPerks) * shield base rating * fShieldScalingFactor / 100 + fShieldBaseFactor
other   = S * attacker's weapon base damage * fBlockWeaponScaling / 100 + fBlockWeaponBase
blocked = min(perks(raw * power), fPlayerMaxResistance / 100)
```

`raw` is the shield line when the blocker holds a shield, else the other line, which covers a weapon
and raised bare hands. `power` is `fBlockPowerAttackMult` for a power attack and 1 otherwise. When
`blocked` is above 0, the damage is multiplied by `1 - blocked`.

| Setting | Install | Program default |
| --- | --- | --- |
| `fArmorRatingBase` | 1 | 1 |
| `fArmorRatingMax` | 2.5 | 2.5 |
| `fShieldBaseFactor` | 0.45 | 0.08 |
| `fShieldScalingFactor` | 0.2 | 0.25 |
| `fBlockWeaponBase` | 0.3 | 0.05 |
| `fBlockWeaponScaling` | 0.2 | 0.05 |
| `fBlockPowerAttackMult` | 0.66 | 0.75 |
| `fPlayerMaxResistance` | not set | 85 |

- `S` uses the blocker's current Block value and is not limited to 100. It is the same for the player
  and an NPC: the player's own armour maximum, 1.4, takes no part.
- The shield's tempering does not count. ShieldPerks is an actor value, added as it is.
- The cap holds for every blocker, not only the player.
- The perks are the blocker's `Mod Percent Blocked` entries. `PerkSkillBoosts` and
  `AlchemySkillBoosts` hold the fortify terms here too: `1 + Block Modifier / 100` and
  `1 + Block Power Modifier / 100`. They multiply the whole fraction, the base part included.
- The other line uses the attacker's weapon, not the blocker's. UESP "Skyrim:Block" says so too. The
  other reading would make a warhammer the best thing to block with.
- Bare hands have a base damage of 0 here, so a block against a punch or a bite stops only the flat
  0.3. An arrow uses the shield line, without the power factor.
- Nothing reads `fBlockSkillMult`, `fBlockMax`, or `fBlockAmountWeaponMult`.

### What a block needs

- A melee hit: the direction to the attacker is at most 35 degrees to either side of the blocker's
  heading. This is `fCombatHitConeAngle`, which no data file sets. Height and pitch do not count, and
  the attack's own strike angle takes no part. For a player on foot, the free-look turn of the camera
  is added to the heading.
- An arrow: it strikes the [body of the shield](projectiles.md#an-arrow-on-a-shield), and the target
  is blocking. No angle counts. An arrow that strikes the body behind a raised shield is not blocked.

A hit that fails this is not blocked at all: it is not reduced, costs no stamina, and teaches no
Block skill. Example: an attacker 30 degrees to the side is blocked, and one at 40 degrees is not.

Example: the 15.4 power attack above lands on an NPC with Block 40 and an iron shield (20). `S` is
1.6, and the raw fraction is `1.6 * 20 * 0.2 / 100 + 0.45 = 0.514`. The power attack makes it
`0.514 * 0.66 = 0.339`. Without armour, the hit does `15.4 * (1 - 0.339) = 10.18`.

A power punch of 8 blocked with a weapon: `0.3 * 0.66 = 0.198`, and `8 * (1 - 0.198) = 6.4`.

## Armour and weapon resist

Armour. UESP "Skyrim:Armor":

```text
pieceRating = ceil((DNAM rating + tempering) * (factor + ArmorPerks)), then the perk entry point
rating = sum(pieceRating) + Damage Resist
factor = fArmorRatingBase + (top - fArmorRatingBase) * armourSkill / 100
top = fArmorRatingPCMax (1.4) for the player, fArmorRatingMax (2.5) for an NPC
armour = rating * fArmorScalingFactor / 100 + fArmorBaseFactor * pieces
```

The armour skill is Light Armor or Heavy Armor, by the piece's `BOD2` type. A clothing piece is
skipped and does not count as a piece. The steps of one piece are on [armour
rating](../items/inventory-equipment.md#armour-rating). `armour` is capped at `fMaxArmorRating`
percent (80). Arrows go through the same armour factor.

### Weapon resist

A weapon whose `WEAP` `DNAM` names a resist actor value (39 to 45, [item
records](../formats/item-records.md#weap)) cuts its physical damage a second time, after armour
and before the block. With r = min(the target's current value of that actor value, 100) / 100,
the damage is multiplied by 1 - r when r is above 0. Zero or negative resistance changes
nothing, no game setting takes part, and the player is treated like any target. Example: a
sword with resist Resist Fire (41) against 50 fire resistance does half damage. No vanilla
`WEAP` sets a resist.

## Power attacks and bashes

A press of the attack button waits. Released before 0.3 seconds, it is a plain swing
(`attackStart`). Held for 0.3 seconds, it is a power attack. The 0.3 seconds is the default of the
INI setting `fInitialPowerAttackDelay`. The power attack's
event follows the movement keys: `attackPowerStartForward`, `attackPowerStartBackward`,
`attackPowerStartLeft`, `attackPowerStartRight`, or `attackPowerStartInPlace`. All five are
declared by `0_master.hkx` on the install.

A power attack costs stamina (UESP "Skyrim:Combat"), paid at the [hit
frame](attack-data.md#stamina):

```text
cost = (fStaminaAttackWeaponBase + weaponWeight * fStaminaAttackWeaponMult)
         * fPowerAttackStaminaPenalty
```

With the install's 20, 1, and 2, a 10-weight sword costs 60 stamina. Below one point of stamina,
a held press plays the plain swing instead. After a power attack, the next one waits
`fPowerAttackCoolDownTime` seconds (0 on the install).

With the guard up, a press is a bash (`bashStart`) and costs `fStaminaBashBase` (35). Held, it is
a power bash (`bashPowerStart`, `fStaminaPowerBashBase`, 55), but only with the Power Bash perk.
A bash reaches `fCombatBashReach` whatever the weapon. Its damage is from UESP "Skyrim:Block":

```text
bash = source * 0.5 * (min + blockSkill / 100 * (max - min))
power bash = 3 * bash
```

The 0.5 and the 3 are the `ATKD` multipliers of `bashStart` (0.5) and `bashPowerStart` (1.5).
`source` is the shield's base armour rating, or the weapon's base damage without a shield, or 1 with
bare hands. The `Mod Bashing Damage` perks come before the `ATKD` multiplier. The result then goes
through the [same order](#the-order-of-the-terms) as a hit, from the reference scale on. The
pairs are `fShieldBashPCMin`/`fShieldBashPCMax` and `fWeaponBashPCMin`/`fWeaponBashPCMax` for the
player, and the same names without `PC` for an NPC. `Skyrim.esm` carries only `fShieldBashMin`,
`fShieldBashMax`, `fShieldBashPCMax`, and `fWeaponBashMax`. The others keep the values UESP lists.

The perks of a bash get no weapon to test, whatever the hands hold. So a perk entry with a condition
on the weapon does nothing. UESP says that a bash is not scaled by fortify effects, and this is why:
their entries want a weapon keyword. The Marksman Power Modifier has no condition, so a marksman
potion does scale the player's bash.

## Reflect Damage

The defender's `ReflectDamage` actor value (163) is a percent chance to send a melee hit back to
the attacker (UESP "Skyrim Mod:Actor Value Indices"). The Reflect Blows perk and the Ebony Mail
raise it. The defender still takes the full hit. The attacker takes the same damage the defender
took, after armour and block, as UESP "Skyrim:Heavy Armor" describes. The
[difficulty](difficulty.md) then scales the reflected hit by the actor that receives it: on Master,
an NPC loses half of it. Arrows, spells, and a reflected hit do not reflect.
