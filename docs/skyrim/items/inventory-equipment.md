---
type: Game Behaviour
title: Inventory and equipment
description: What an NPC wears, which hands an item fills, how ownership is meant, and carry weight.
tags: [engine, inventory, equipment, app-ui]
---

# Inventory and equipment

A null `XOWN` means no owner. It does not mean "owned by form 0".

## What an NPC wears

One routine decides what an NPC wears. It takes off what the NPC wears, except items a script
locked on, then puts on the items of its current outfit. Then it picks armour, then weapons.

### The outfit

Each outfit piece carries a mark of its outfit. The outfit is given again only as a whole, and only
when the NPC holds no piece with that mark:

- One piece of several is taken: nothing new is given. The next run puts on the pieces that are
  left.
- All marked pieces are gone: the next run gives a living NPC the whole outfit again. Leveled
  entries are rolled again at the actor's level.
- A dead NPC whose inventory has changed gets nothing. Any removal counts as a change.

When outfit armour needs a slot that a locked worn item still covers, the outfit pieces are not put
on. A horse is an example.

### The armour pick

Armour is picked for a teammate only, for body slots 0 to 31 in turn. The score of a held armour
is its [armour rating](#armour-rating) for this actor. The temper counts as it does for the player,
and one keyword of the game's default objects doubles the temper part.

- Clothing scores 0. The score to beat starts below every number, so clothing is worn when nothing
  else fits the slot.
- A slot whose worn item a script locked on is left alone.
- Items of the actor's own base container are tested first, in record order. Given items come
  after, in list order.
- A strictly higher score wins. A given item with the same score wins when its gold value is higher:
  the base value with temper and enchantment, as the inventory shows it. This holds against another
  given item and against an item of the base container, also at score 0. With an equal gold value
  the earlier item stays. Two tied items of the base container keep the first one. The number of
  copies held does not count.
- A later slot's pick can take off an earlier one it overlaps.

### The weapon pick

Weapons are picked for every living actor:

1. For each animation type from sword to crossbow, except staff, the best weapon of that type is
   found. Hand to hand is not in the list.
2. The score is the weapon's damage with the actor's skill, times its speed, times 1.0 for melee
   or 0.2 for a bow or crossbow, times the combat style's melee or ranged weight. The temper and
   the perks do not count here.
3. A bound weapon gets 100,000 more, so it always wins.
4. A weapon only the player may use, or one the race cannot use, is left out. The score to beat
   starts at 0.
5. A tie between weapons of the base container goes to the higher gold value. A given weapon must
   be strictly better.
6. Of the best two-handed sword and the best two-handed axe, only the better one stays. On a tie
   the axe stays.
7. The best of all types is worn. On a tie the lower animation type wins, so a sword comes before
   a dagger.

With the normal INI file only one weapon is worn. A switch there allows the number of "geared up
weapons" of the `NPC_` record instead. A bow or crossbow also takes ammunition. Every kind of
ammunition scores 1, so the first matching one is worn, with its whole count.

Example: a teammate with `OneHanded` 30 holds an iron sword and a tempered iron sword. The temper
does not count, so the two score the same.

A dead or dying NPC, or one whose package puts weapons away or sleeps in a bed, skips the weapon
pick.

### When the routine runs

| Event | The routine |
| --- | --- |
| The 3D of a living NPC is built fresh, with nothing worn | Runs. While a save loads, it does not run for an NPC whose changed inventory the save holds |
| Reset, respawn, or an outfit change by a script | Runs |
| Armour or a weapon that is not bound moves between the player and a teammate, either way | Runs |
| Papyrus `AddItem` on an NPC | Runs |
| Papyrus `RemoveItem` on an NPC, or the console's | Runs only when the item was worn, the NPC has 3D, and its cell is attached |
| Papyrus `RemoveAllItems` on an NPC | Does not run. Only the model of an NPC near the player is refreshed |
| Looting or pickpocketing | Does not run. Only the model is refreshed, so the slot looks empty |

Outfit pieces can lie in the inventory before the first load, not worn: the game adds them early when
the base record holds a leveled list.

After a `RemoveItem`, an NPC at the High or Middle-high [AI process
level](../ai/ai-process-levels.md) runs it with the next refresh of its model, and an NPC at another
level runs it at once.

The routine has no timer, and the start of combat does not run it. So an NPC that is not a teammate
never wears armour it is given, and a dismissed follower goes back to its outfit at its next run.

One step works without the routine: when a weapon is removed from a living NPC that is not fighting,
and its hand is now empty, the NPC equips its best remaining weapon at once. `RemoveAllItems` does
not do this step.

`RemoveAllItems` moves the worn outfit pieces like any other item, so an NPC near the player looks
naked. It gets the whole outfit again at the next run of the routine, when it holds no marked piece
any more, and leveled entries are rolled again.

A dead NPC whose cell loads:

- Killed in play: the routine does not run. The body keeps what it wears.
- Placed with "Starts Dead": the routine runs when the 3D is built fresh. It adds the outfit when
  none is held, and puts it on. It picks no weapon.

## Hand occupancy

Which hands a weapon fills does not come from a bit field on the item. It comes from the `WEAP`
`ETYP` link, resolved through the `EQUP` records of the same plugin
([shout records](../formats/shouts-equip-slots.md)):

| Slot | Hands |
| --- | --- |
| `EitherHand` | right, or left when equipped into the left hand |
| `BothHands` | both |
| `Shield` | left |
| A slot that names no hand, like `Voice` or `Potion` | none |

A shield is the one armour piece with an `ETYP`: it names `Shield`, so it fills the left hand.
That makes a shield and a two-handed weapon conflict, and equipping one unequips the other, as in
the game. Other vanilla armour has no `ETYP` and fills no hand.

Ammunition (`AMMO`) fills neither a hand nor a body slot. It has a slot of its own, so equipping
one kind of arrow unequips the other, and it never conflicts with a weapon or armour.

Scrolls use the same slots: 90 have `EitherHand` and 14 have `BothHands`. When something fills both
hands of the player, the game remembers what they held and can give it back
([which hand](hands.md#what-it-replaces)).

In vanilla, 5 weapons have no `ETYP` at all, and every other one resolves.

A spell's `ETYP` needs one difference a weapon's never did. `BothHands` and `EitherHand` name the
same two parents. They differ only in the "use all parents" byte of `DATA`, because the player
chooses the hand for a spell.

## Where a bow hangs

| Weapon | Drawn | Sheathed | Its arrow or bolt in the hand |
| --- | --- | --- | --- |
| Bow | the left-hand node (`SHIELD`) | the bow node on the back | the right-hand weapon node (`WEAPON`) |
| Crossbow | the right-hand weapon node (`WEAPON`) | the bow node on the back | the right-hand magic node |

The events for drawing and sheathing move the model between the back and the hand. Nothing moves it
from one hand to the other.

## A broken model

When an object with destruction data (`DEST`) reaches a stage that names a replacement model, the
placed reference keeps that model, also in a save. It happens when the object is damaged, and when
its cell loads with the damage already done. No plugin field or script function sets it, and
picking up, wearing, or dropping an item does not. No vanilla weapon, armour, ammunition, or misc
item has destruction data, so a placed one shows the model of its record.

## Armour rating

The game computes the rating of each worn piece by itself:

1. Take the armour value of the piece plus its tempering part.
2. Multiply by (skill factor + the `ArmorPerks` actor value).
3. Round up to a whole number.
4. Apply the armour rating [perk entry point](../progression/perk-entry-points.md).

Then the pieces are added together. Clothing is skipped.

```text
skill factor = fArmorRatingBase + (top - fArmorRatingBase) x skill / 100
top = fArmorRatingPCMax (1.4) for the player, fArmorRatingMax (2.5) for others
```

`fArmorRatingBase` is 1. The skill is heavy or light armour, by the type of the piece. `ArmorPerks`
is added to the skill factor, so a value of 0.1 adds 10 % of the piece's rating before skill. How
the sum cuts damage is on [melee damage](../combat/melee-damage.md#armour-and-weapon-resist).

Example: the player has skill 50 and `ArmorPerks` 0.1. The factor is 1.2 + 0.1 = 1.3. A piece of 26
gives 33.8, so 34 before the perks.

## Carry weight

The player is over-encumbered when the carried weight is above the `CarryWeight` actor value ([UESP
Carry Weight](https://en.uesp.net/wiki/Skyrim:Carry_Weight)). Worn armour counts at its perk weight
([perk entry points](../progression/perk-entry-points.md#armour-weight)). An over-encumbered player
can only walk: run and sprint fall back to walking. The HUD shows `sOverEncumbered` once, when the
state starts. Fast travel is refused too ([world map](../ui/world-map.md)). A player who rides is
never over-encumbered, and an NPC never is.

### Items with no weight

Every `AMMO` record, bolts too, and the lockpick (`Skyrim.esm` `00000A`) have no weight while
Survival Mode is off. The record keeps its 0.1. In Survival Mode the record weight counts unchanged.
The mode is on while the global `Survival_ModeToggle` is exactly 1, and the game reads it each time
it needs a weight. No flag and no keyword of an item matters. A lockpick with another FormID keeps
its weight, and gold has a record weight of 0 in both modes.

"No weight" is the number -1 inside the game, and not 0. What a reader makes of it differs:

| Reader | One arrow, mode off | One arrow, mode on |
| --- | --- | --- |
| Weight carried by the player or an NPC | 0 | 0.1 |
| [Item card](../ui/item-card.md), [crosshair](../ui/hud.md), and the sort by weight | 0 | 0.1 |
| Weight limit of a [follower's trade](barter.md#a-followers-trade) and the gift menu | 0, always passes | 0.1 |
| [Pickpocket chance](../crime/pickpocket.md#the-chance) | -1 | 0.1 |
| [Victim of a theft](../crime/theft.md#the-victim) from the world | -1 | 0.1 |

Example: 100 iron arrows add 0 to the weight carried, and 10 in Survival Mode.
