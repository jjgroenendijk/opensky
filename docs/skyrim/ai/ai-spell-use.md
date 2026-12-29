---
type: Game Behaviour
title: AI spell use
description: "Where an NPC gets its spells from, and how the game rates a spell it could cast."
tags: [engine, magic, combat, combat-ai, npc, spells]
---

# AI spell use

An NPC that owns spells casts them in a fight.

## Where an NPC's spells come from

The spells are read from records, beside the spellbook:

| Source | Field | Inherited through |
| --- | --- | --- |
| The `NPC_` | `SPLO` list | `ACBS` "Use Spell List": a record passes its list up only while that bit is set |
| The actor's `RACE` | `SPLO` list | The traits template, because the race an actor is comes from its traits |

An entry may name a leveled spell list (`LVSP`), and for vanilla casters the useful ones do. In
`Skyrim.esm`, `LvlBanditWizard` has seven `SPLO` entries. Every one that is a `SPEL` is a self buff
or a heal: Ironflesh, a ward, two heals, a racial ability, and a Breton power. Its attack spells are
behind two `LVSP` records, `LSpellBandit03FireFrostShock` and `LSpellBandit05FireFrostShock`, each
with three choices at level 1. Without expanding those, a vanilla caster knows nothing to throw. The
list rolls for the actor's base at its encounter level, the same roll the template chain uses for an
`LVLN` and the outfit chain for an `LVLI` ([leveled lists](../items/leveled-lists.md)).

## How the game rates a spell

The game rates each spell an NPC could cast, then takes the best one it can use and afford.

### Each effect

A fixed table rates the effects. An effect finds its row by four things: its archetype, its primary
actor value (only where the row names one), whether the `MGEF` is hostile (flag `0x01`), and whether
the spell's delivery is Self. The value modifier rows also cover the absorb (4), dual value modifier
(5), accumulate magnitude (32), and peak value modifier (34) archetypes.

| Archetype, actor value | Hostile, not Self | Weight | Rates | Min cast time setting |
| --- | --- | --- | --- | --- |
| Value modifier, Health (24) | yes | 1 | magnitude | `fCombatMagicOffensiveMinCastTime` (3) |
| Value modifier, Magicka (25) | yes | 0.5 | magnitude | offensive (3) |
| Value modifier, Stamina (26) | yes | 0.33 | magnitude | offensive (3) |
| Stagger (33) | yes | 10 | magnitude | `fCombatMagicDefaultMinCastTime` (1) |
| Disarm (9) | yes | 10 | magnitude | default (1) |
| Command Summoned (10) | yes | 10 | magnitude | `fCombatMagicTargetEffectMinCastTime` (10) |
| Banish (42), Confidence (1) | yes | 5 | magnitude | target effect (10) |
| Turn Undead (24), Confidence (1) | yes | 3 | magnitude | target effect (10) |
| Paralysis (21), actor value 53 | yes | 20 | effect cost | `fCombatMagicParalyzeMinCastTime` (2) |
| Script (1) | yes | 1 | script AI score | default (1) |
| Value modifier, Health (24) | no, Self | 1 | magnitude | default (1) |
| Value modifier, Magicka (25) | no, Self | 0.33 | magnitude | default (1) |
| Value modifier, Stamina (26) | no, Self | 0.1 | magnitude | default (1) |
| Value modifier, Ward Power (63) | no, Self | 1 | magnitude | `fCombatMagicWardMinCastTime` (1.5) |
| Summon (18) | no, Self | 1 | effect cost | `fCombatMagicSummonMinCastTime` (15) |
| Summon (18) | no, not Self | 1 | effect cost | summon (15) |
| Cloak (35) | no, Self | 1 | magnitude | `fCombatMagicCloakMinCastTime` (5) |
| Light (12) | no, Self | 1 | effect cost | `fCombatMagicLightMinCastTime` (10) |
| Invisibility (11), actor value 54 | no, Self | 1 | effect cost | `fCombatMagicInvisibilityMinCastTime` (15) |
| Bound Weapon (17) | no, Self | 1 | effect cost | default (1) |
| Value modifier, Damage Resist (39) | no, Self | 1 | magnitude | `fCombatMagicArmorMinCastTime` (15) |
| Reanimate (22) | no, not Self | 10 | magnitude | `fCombatMagicReanimateMinCastTime` (15) |
| Script (1) | no, Self | 1 | script AI score | default (1) |

An effect that matches no row scores 0, for example Demoralize (7) or a Slow on Speed Mult. The
magnitude is 0 when the `MGEF` has the No Magnitude flag (`0x400`).

```text
value    = (magnitude or effect cost) x share
duration = 3 for a concentration spell (fCombatMagicConcentrationScoreDuration)
           else max(duration, 1), plus taper duration x taper weight x 0.5
           when the MGEF has neither No Duration (0x200) nor No Magnitude (0x400)
score    = value x duration x row weight
```

- The share is 1. A dual value modifier rates its second actor value the same way, with the
  `MGEF` second actor value weight as the share, and adds it.
- A Script row ignores all of this: its score is the `MGEF` script AI score times the row weight.
- A hostile effect is multiplied by the target's resistance multiplier, `(1 - R1 / 100) x (1 - R2 /
  100)`. `R1` is `Resist Magic`, or `Resist Poison` for a poison. `R2` is the resist actor value the
  effect names, when it is a different one. The result is 0 when either value is 100 or more. There
  is no lower limit, so a weakness raises the score: Resist Fire -50 gives 1.5. When the target is
  the player, each value counts as at most 85. An effect that is not hostile has a multiplier of 1.
- Magicka and Stamina damage score 0 unless the target holds more than 20% of that value, and:
  - for Magicka: the target has a spell, a scroll, or a staff equipped;
  - for Stamina: it holds a melee weapon in the right hand, or has that hand empty with no spell. A
    bow or a staff fails.

### The spell

- The spell's score is the sum of its effect scores.
- The best scoring effect whose row has a rule for its use decides how the NPC uses the spell. The
  first effect wins a tie. It can decide with a score of 0, when nothing with a rule scores higher.
- Three rows have no such rule: hostile `Magicka` damage, hostile `Stamina` damage, and Self
  `Stamina`. They only add to the score, and their min cast time is never used. A spell with only
  such effects is not listed at all. The same is true for a scroll, a staff, a shout, or a potion.
- The two parts of a dual value modifier compete on their own.
- The deciding effect also gives the duration of the spell: its plain duration, without the taper. A
  concentration spell counts as 0. Example: armour of 40 for 60 s scores 2,400, and armour of 100 for
  20 s scores 2,000. A spell with both is a long effect of 60 s.
- The item score is the spell score times the combat style's magic score multiplier (the shout
  multiplier for a shout, the staff multiplier for a staff, and 1 for a scroll or a potion). It
  doubles, by
  `fCombatInventoryRangedScoreMult` (2), when the spell reaches farther than `fCombatRangedDistance`
  (1024).
- The spell is no option when its cost is above the maximum of its cost actor value. The present value
  counts only in the [choice](../combat/magic-choice.md#cost-and-budget).
  For a concentration spell the cost is multiplied by the deciding row's min cast time. An item
  paid with charge (actor values 64 and 82) skips this test when the item list is built; the
  equipment choice and the use-now pick test its charge instead
  ([combat equipment](../combat/equipment.md)).
- A target beyond the range plus reach (plus `fCombatInventoryMaxRangeEquippedBonus`, 384, when the
  spell is readied) multiplies the score by `fCombatInventoryMaxRangeScoreMult` (0.1) times the
  range plus reach over the distance. A target inside the minimum range (plus
  `fCombatInventoryMinRangeUnequippedBonus`, 256, when not readied) multiplies it by
  `fCombatInventoryMinRangeScoreMult` (0.1). A readied spell adds
  `fCombatInventoryEquippedScoreBonus` (0.1).
- The candidates are sorted by score. The [equipment
  choice](../combat/equipment.md#classes-and-passes) takes one item for each pass, by slot. No roll
  and no cost tie-break were found.
- An NPC lists a spell only when its skill reaches the minimum skill of the school of every effect.
- The score never counts the area, the number of foes near, or an ally in the way.

When each kind of spell is cast, and which kinds an NPC never uses, is on the
[NPC casting](../combat/npc-casting.md) page.

Example: a Firebolt has a fire damage effect of magnitude 25, duration 0, taper weight 0.3, and
taper duration 1. The duration factor is `1 + 1 x 0.3 x 0.5 = 1.15`, so it scores
`25 x 1.15 = 28.75`. Its stagger effect is not hostile and scores 0. An Ice Spike's frost damage is
a dual value modifier of magnitude 25 with No Duration: Health gives 25, and its second actor value,
Stamina with weight 1, gives `25 x 0.33 = 8.25`, so it scores 33.25. Both reach past 1024 units, so
both item scores double, and the Ice Spike wins.
