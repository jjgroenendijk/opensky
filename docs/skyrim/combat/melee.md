---
type: Game Behaviour
title: Melee combat
description: Draw and sheath, attack and combo marks, reach and the hit cone, damage, stagger, impact
  sound, and the left hand in the game's melee combat.
tags: [engine, combat, melee, behavior-graph, weapons, damage, gmst]
---

# Melee combat

## Draw and sheath

| State | The weapon is on |
| --- | --- |
| Sheathed | The sheath node |
| Drawing | The sheath node |
| Drawn | The hand node (`Weapon`) |
| Sheathing | The hand node |

The weapon moves on a clip mark, not on the request. After the request the weapon stays where it
is. When the equip clip sends `weaponDraw`, the weapon goes to the hand and the draw is finished
([the draw](../animation/actor-graphs.md#when-an-attack-may-start)). The node names are on the
[actor resolution](../actors/actor-resolution.md) page.

Some equip clips also have the mark `BeginWeaponDraw`. `1HM_Equip.hkx`, `Bow_Equip.hkx`, and
`CrossBow_Equip.hkx` have it at time 0.0. `Dag_Equip.hkx`, `Axe_Equip.hkx`, `Mac_Equip.hkx`,
`2HC_Equip.hkx`, and `2HW_Equip.hkx` do not, and only mark `weaponDraw` in the middle of the clip.
The graph's `WeapEquip_Out` is the transition `0_master.hkx` takes into `Weap_Readied_State`, and
`Unequip_Out` is its mirror. A readied spell's clip ends on `Magic_Equip_Out` instead. Its sheathe
ends on `Magic_Unequip_Out`: `Unequip` takes the spell hand straight back to `MT_Behavior_State`,
with no `BeginWeaponSheathe` or `Unequip_Out`.

## Combos

An attack clip marks a combo window with `AttackWinStart` and `AttackWinEnd`. A left-hand clip,
such as the left punch of the unarmed combo, uses `AttackWinStartLeft` and `AttackWinEndLeft`. In
`1hm_behavior.hkx`, an `attackStart` raised inside that window takes the transition into the next
swing of the combo.

After the contact frame, an open window reads as `GetAttackState` 4 (next attack). Before contact,
the swing's own phase wins, so a window that opens early cannot hide the hit.

## Reach and the hit volume

Reach is the documented combat distance formula:

```text
reach = fCombatDistance * actorScale * WEAP.reach
```

UESP "Skyrim Mod:Mod File Format/WEAP" states it for `DNAM` offset `0x08`: "For melee weapons,
this is a multiplier used in the reach formula: `fCombatDistance * NPCScale * WeaponReach`".
xEdit names the same `DNAM` member at the same offset. `fCombatDistance` is 141.000 on the local
install.

That formula covers a melee weapon. The other cases, each times the actor's scale:

| Case | Reach |
| --- | --- |
| No weapon, or the built-in fists | The race's unarmed reach, without `fCombatDistance` |
| A shield bash | `fCombatBashReach` (141 in `Skyrim.esm`) |
| A bow, staff, or crossbow | 128 |

For the player in a kill camera, the reach is also multiplied by `fVATSMeleeReachMult`. For example,
`NordRace` at scale 1 reaches 96 units unarmed, and a sword with reach 1 reaches 141. The game tests
each attack against a cone from its [attack data](attack-data.md#the-hit-cone): a half-angle of the
`ATKD` strike angle (default 35 degrees), turned by the attack angle.

The distance is 3D, from centre to centre, less both radii. When both actors swim and their bodies
overlap in height, the flat distance counts instead. The reach is the same as on land.

## Targets

A swing hits one target. The CK wiki "Perk Entry Point" page says the game's default swing is
"akin to firing a single invisible bullet". An NPC hits only its combat target. An attacker with
no combat target, normally the player, hits the actor with the smallest angle from its heading,
not the nearest one. The `Set Sweep Attack` perk entry point (the Sweep perk) adds every other
actor in reach and within twice the cone ([the hit cone](attack-data.md#the-hit-cone)). It works for
an NPC with the perk too. Each extra target gets its own full hit: damage, armour, block, and
stagger.

An NPC in combat hurts only its combat targets. Its hit on any other actor does no damage and no
stagger, and only the contact effect and sound follow. So a sweeping NPC hurts all its enemies in
the arc and none of its allies. The player has no such rule: the player's sweep hurts everyone,
followers too.

## Damage

Unblocked damage starts from the `WEAP` `DATA` base damage, scaled by skill and by the attack's
`ATKD` damage multiplier. The whole formula, with blocking and the bonus terms, is on the
[melee damage](melee-damage.md) page.

## Stagger

Which hit staggers, with what magnitude and direction, follows the game's rule in
[hit reactions](hit-reactions.md). A bash on a target that is starting an attack gives it a large
recoil (`recoilLargeStart`) instead of a stagger. A blocked hit raises `blockHitStart` on the
target and `recoilStart` on the attacker. `staggerDirection` is written with the magnitude.

The Disarm perk spells only fire on a second roll: `iPerkAttackDisarmChance` (50) for an attack,
`iPerkBlockDisarmChance` (50) for a bash. UESP "Skyrim:Block" gives the 50% chance for Disarming
Bash (<https://en.uesp.net/wiki/Skyrim:Block>). A disarmed player sees `sPlayerDisarmedMessage`.

## Impact sound

This is the footstep chain with one link changed:

```text
footstep: graph event -> FSTP tag -> IPDS -> IPCT for the material -> SNDR
melee: HitFrame -> WEAP INAM -> IPDS -> IPCT for the material -> SNDR
```

From `IPDS` on, the two chains are the same ([footstep](../formats/footstep.md)). `WEAP` `INAM` is
"Normal weapon swing impact set. Points to a IPDS" (UESP). `BIDS` is the block and bash set, read
only by a bash ([item records](../formats/item-records.md)).

In the game the impact is a pair of an impact set and a material:

| Hit | Impact set | Material |
| --- | --- | --- |
| Normal | The weapon's `INAM`; with no weapon or the default unarmed weapon `0x1F4`, the attacker's race `NAM5` | The struck actor's race `NAM4` |
| Blocked by a shield | The weapon's `INAM`, even the unarmed one; with no weapon, the attacker's `NAM5` | The shield's `ARMO` `BAMT`, else `NAM4` |
| Blocked by a weapon | As above | The blocking weapon's `WEAP` `BAMT` |
| Bash | The attacker's shield `ARMO` `BIDS`, else its weapon `WEAP` `BIDS` | `NAM4`, or the target weapon's `BAMT` for a bash on a held weapon |

Worn armour, body part data, and ragdoll materials play no part. With no entry for the material
in the set, the hit has no impact. When the player is the attacker of a normal hit, an impact with
a second sound (`NAM1`) plays that one in place of its main sound. A bash falls back from the
shield's `BIDS` to the weapon's `BIDS`, then to the equipped weapon's. A hit blocked by a weapon
with no `BAMT` has no impact.
The blood spray is the impact's model and the blood decal its texture set. A race with both
flags `0x2000` and `0x4000` shows no blood step at all; one flag alone changes nothing
([blood around a hit](../formats/body-parts.md#blood-around-a-hit)).

The game's two-button rules, with left, dual, and power attacks, are in
[attack input](attack-input.md).

## The left hand

A one-handed weapon equipped into the left hand ([inventory
state](../items/inventory-state.md#the-left-hand)) takes the block button. The player cannot block
then; UESP ([Block](https://en.uesp.net/wiki/Skyrim:Block)) says the same. The left button follows
the [attack input](attack-input.md) rules:

- A tap raises `attackStartLeftHand`. A hold past 0.3 seconds raises the left power attack for the
  move direction: `attackPowerStartInPlaceLeftHand`, `attackPowerStartForwardLeftHand`,
  `attackPowerStartBackLeftHand`, `attackPowerStartLeftLeftHand`, or
  `attackPowerStartRightLeftHand`. These are the `animationEvent` of the install's left-hand
  attack idles.
- When both hands hold a sword, dagger, war axe, or mace, a press of the other button within 0.05
  seconds of the first makes one dual press. A tap raises `attackStartDualWield`. A hold of both
  buttons raises `attackPowerStartDualWield`.
- A left strike uses the left weapon's damage, reach, and enchantment. A dual tap lands one blow with
  each weapon at the same moment, and a dual power attack lands three, left, right, and left
  ([hit frames](hit-frames.md)).
- Every power attack pays the right-hand weapon's price at each of its hit frames, the left-hand and
  the dual ones too ([hit frames](hit-frames.md#stamina)).
