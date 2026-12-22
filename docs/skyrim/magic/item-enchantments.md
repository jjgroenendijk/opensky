---
type: Game Behaviour
title: Item enchantments
description: The three shapes of an enchantment, how charge and recharging work, how a worn enchantment and
  its restriction behave, and which actor values fortify effects move.
tags: [engine, magic, enchantments, combat, inventory]
---

# Item enchantments

A weapon's enchantment fires on whatever it hits and spends charge. A worn item's enchantment grants
its effects while it is worn. A fortify effect from either one moves a damage number. The records
are on the [enchantment records](../formats/enchantments.md) page. An enchantment the player made at
an enchanter acts the same way; [enchanting](../items/enchanting.md) says how it is made.

## Three shapes

The Creation Kit wiki states the authoring rules (<https://ck.uesp.net/wiki/Enchantment>): "Armor
Enchantments must use the 'Constant Effect' casting type" and "can only have 'Self' as their
delivery type". Weapons "can only have 'Contact'". Staves "can only use 'Aimed' or 'Target
Location'". Counted across the active load order:

| Reached from | Shape | Count |
| --- | --- | --- |
| `ARMO` `EITM` | Enchantment, constant effect, self | 2,885 |
| `WEAP` `EITM` | Enchantment, fire and forget, touch | 2,939 |
| `WEAP` `EITM` | Staff enchantment, aimed, target actor, or target location | 86 |

So the casting type chooses the behavior, not the record type: constant effect is worn, a weapon's
is contact, and a staff is neither. Every enchanted item in the load order falls into one of the
three, so an unexpected shape shows up as a wrong count, not a skipped item.

A staff's trigger is a staff attack, not a landed hit, and
that belongs to the animation graph. Firing a staff's spell on contact is not what a staff does.

## Charge

Full charge is the weapon's own `EAMT`. `ARMO` has no such field, which fits a worn enchantment
spending nothing. The cost of one hit is worked out like this:

1. A manual-cost enchantment costs its written `ENIT` cost. Skill does not change it.
2. Any other enchantment: add the base cost of each effect x a skill multiplier. The skill is the
   wielder's skill in that effect's own magic school, from 0 to 100. An effect without a school
   uses 1. Effects with the hidden-in-cost flag are left out.
3. Then the wielder's Mod Spell Cost perks apply.

| Wielder | Skill multiplier |
| --- | --- |
| Player | 1 − (0.0025 x skill)^0.65 |
| NPC | 0.5 x (1 − (0.005 x skill)^0.5) |

The settings are `fMagicCasterPCSkillCostBase` (0.0025), `fMagicPCSkillCostScale` (0.65),
`fMagicCasterSkillCostMult` (0.5), and `fMagicSkillCostScale` (0.5). The NPC's 0.005 is built into
the game. At skill 100 the player pays 0.594 of the cost, which gives about 1.68 times the uses.
This is UESP's "about 1.7 times the uses documented here"
(<https://en.uesp.net/wiki/Skyrim:Generic_Magic_Weapons>).

The enchantment works when the charge is at least the cost rounded down, and then the exact cost is
taken. A bow pays when the arrow leaves, not when it hits. An enchantment the player made is a
manual-cost one, so its cost stays as it was when it was made. With too little charge there is no
effect. The player sees `sMagicCastInsufficientItemCharge` and hears a sound, once for that hand
until it is reset. An enchantment with zero cost is unmetered: it fires forever and writes no
charge.

Example: effects with a summed base cost of 20, all of one school. A player with skill 100 pays
`20 x 0.594 = 11.9`. An NPC with skill 100 pays `20 x 0.146 = 2.9`.

UESP's Generic Magic Weapons page prints a "Charge/Cost = Uses" column for every generated magic
weapon, as "base values, equivalent to the values for a player with 0 in all skills". Five rows
checked against the install agree on all three numbers:

| Weapon | Charge | Cost | Uses |
| --- | --- | --- | --- |
| Dwarven Warhammer of Absorption | 1000 | 18 | 55 |
| Ebony Battleaxe of the Vampire | 3000 | 109 | 27 |
| Iron Battleaxe of Dismay | 500 | 7 | 71 |
| Imperial Bow of Cowardice | 300 | 11 | 27 |
| Elven Battleaxe of Banishing | 2000 | 138 | 14 |

Vanilla's enchanting menu refuses a soul gem too small for "at least one charge"
(<https://en.uesp.net/wiki/Skyrim:Enchanting>).

## Recharging

A soul gem puts its soul's charge back, up to the full charge, and is used up. UESP gives the charge
of each soul: 250 petty, 500 lesser, 1000 common, 2000 greater, and 3000 grand
(<https://en.uesp.net/wiki/Skyrim:Souls>). A black soul counts as grand. A gem with the
`ReusableSoulGem` keyword, such as Azura's Star, empties and stays. The game lets the player pick
the gem. A recharge gives Enchanting experience by the soul's size
([enchanting](../items/enchanting.md#experience)).

Soul Squeezer adds 250 to every soul through `Mod Soul Gem Recharge` (49), as an add-value entry in
the install. UESP describes it the same way: "This treats all souls as having 250 larger size when
used for recharging" (<https://en.uesp.net/wiki/Skyrim:Enchanting>).

Soul Siphon recharges the killer's weapon at a killing blow. `Mod Soul Pct Captured to Weapon` (78)
is a set-value entry of 0.05, and its target tab requires `HasKeyword ActorTypeNPC == 0` on the
victim. So the data itself leaves people out, which matches UESP: "Death blows to creatures, but not
people". The weapon gets that share of the victim's soul charge, sized as [soul trap](soul-trap.md)

UESP says it does not work with staves.

In the game, Soul Siphon recharges the weapon in the hand that gave the killing hit. That weapon
must be enchanted and use charge. When the weapon's own enchantment kills, it is that same weapon,
if it is still in that hand. The amount is the perk's value x the charge of the victim's soul, and
the weapon never goes above full. Example: a wolf with a petty soul gives `0.05 x 250 = 12.5`.

## A landed hit

`ENIT` has no "ignore resistance" flag like `SPIT`
does. Its two documented bits are manual cost and extend duration on recast.

## A worn item

A constant effect never expires. 618 of the 620 effect entries behind vanilla
constant-effect enchantments have an `EFIT` duration of zero.

Worn effects are not scaled by resistance. Resistance is for a hostile magnitude arriving from
outside.

The game puts an NPC's outfit on by the normal equip step, when it first sets up the actor's
inventory. Each piece's effects start when that piece is put on. So they work before the player
sees the actor, with no hit, combat, or player action. Example: an outfit ring that fortifies
health already raises the NPC's health when the player first meets the NPC.

A load keeps the [saved effects](active-effects.md#active-effects-in-a-save) of worn items. Putting
the items back on only attaches their models, and an item that is already worn is refused by the
equip step. When the player wears anything, the load does not equip the
player again at all. So the player always keeps the saved effects.

A living NPC that comes into the loaded area in normal play is equipped again when its body model is
built. The game ends the worn enchantment effects, takes everything off, and puts the best items on.
So the old effect finishes and a new one starts, with `OnEffectStart`. Whether this also happens at
a load, for an NPC near the player, is not known.

## The worn restriction

`ENIT`'s worn restriction is a form list of keywords. The Creation Kit describes it as an authoring
rule: "When the player tries to enchant a Weapon or piece of Armor with this Enchantment, only items
that have one of the keywords in this list may be enchanted with it."

Of the 2,727 enchanted `ARMO` records whose enchantment names a
restriction list, 70 have no keyword from their own list. Among them are the Gauldur Amulet and its
three fragments, a Dragon Priest mask, and Cicero's hat.

## Fortify effects in damage

UESP: "Many Fortify Skill enchantments actually affect the action directly instead of increasing
your skill" (<https://en.uesp.net/wiki/Skyrim:Enchanting_Effects>). The records say which value each
one moves. Every one is a Peak Value Modifier with Recover set:

| `MGEF` | Actor value | Index |
| --- | --- | --- |
| `EnchFortifyOneHandedConstantSelf` | One-Handed Modifier | 96 |
| `EnchFortifyTwoHandedConstantSelf` | Two-Handed Modifier | 97 |
| `EnchFortifyArcheryConstantSelf` | Marksman Modifier | 98 |
| `EnchFortifyBlockConstantSelf` | Block Modifier | 99 |
| `AlchFortifyOneHanded` | One-Handed Power Modifier | 135 |
| `AlchFortifyTwoHanded` | Two-Handed Power Modifier | 136 |
| `AlchFortifyMarksman` | Marksman Power Modifier | 137 |
| `AlchFortifyBlock` | Block Power Modifier | 138 |

So each combat action reads two values, the enchantment one and the potion one, and adds them. They
are not the same value: a worn item moves the first, and a potion the second. Reading one would drop
half the sources. The indices are looked up by vanilla name.

The magnitudes are percentage points, as the effects' own descriptions say: "One-handed attacks do
&lt;mag&gt;% more damage" (<https://en.uesp.net/wiki/Skyrim:Fortify_One-handed>), "Bows do
&lt;mag&gt;% more damage" (<https://en.uesp.net/wiki/Skyrim:Fortify_Marksman>), and "Block
&lt;mag&gt;% more damage with your shield" (<https://en.uesp.net/wiki/Skyrim:Fortify_Block>). The
multiplier is `1 + points / 100`, with points added first: the actor value is one sum, and UESP's
example (four 40% items give +160%) adds. Where each one lands is on the
[melee damage](../combat/melee-damage.md) and [projectiles](../combat/projectiles.md) pages.
