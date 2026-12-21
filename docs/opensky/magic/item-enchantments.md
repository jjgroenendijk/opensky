---
type: Subsystem
title: Item enchantments
description: How OpenSky fires a weapon enchantment on a hit and spends charge, applies a worn enchantment,
  stores charge, and what a save keeps.
tags: [engine, magic, enchantments, combat, inventory]
---

# Item enchantments

The game's rules are on [the Skyrim page](../../skyrim/magic/item-enchantments.md).

## Charge

The charge is spent before the effects apply, and once. A blade pays when it hits, and a bow pays
when the arrow leaves, so a missed arrow costs charge too. An arrow from a bow that cannot pay flies
without the enchantment.

A hit that cannot pay applies nothing. The player then sees `sMagicCastInsufficientItemCharge`
("Your item has insufficient charge"). UESP "Skyrim:Bound Weapon" names this notice for an empty
enchanted weapon. A hit that can pay has paid, even if every entry is an archetype OpenSky does not
run, so a weapon with an unsupported enchantment cannot fire forever.

Each hit works out its cost again. `ItemEnchantmentProfile` keeps the cost and the school of each
effect, and the hit scales each share by the wielder's skill, then runs the Mod Spell Cost perks.
A manual cost, which every enchantment the player makes has, keeps no shares and stays as written.

### Recharging

The game lets the player pick the gem; OpenSky does the same.

## Where charge is stored

Charge is kept on the weapon's best held [item copy](../items/item-copies.md). Two of the same
enchanted sword each have their own charge, and a hit spends the first one. A full copy stores
nothing. An item the owner does not hold, as in a test with no inventory, keeps its charge per base
item in the owner's enchanted item component ([runtime state](../saves/runtime-state.md)). That
component also holds the effects each worn item applied. A charge an older save kept per base item
is read, then moved onto the copy at the next hit or recharge.

## A landed hit

A contact enchantment applies through the same code as a landed spell
([spell delivery](spell-delivery.md)): each hostile entry is scaled by the target's
resistances and handed to the effect runtime. Only the charge is added.

The area rule is the spell rule too. The struck actor gets every entry. An entry with an `EFIT`
area also reaches each other actor within that radius of the contact point: the blade's contact
point for a swing, the impact point for an arrow. One hit spends one charge, however many actors it
reaches.

A swing and an arrow take the same path. The weapon's enchantment is fixed when the swing or shot
starts, so an arrow in the air applies the enchantment of the bow that fired it, not of whatever is
equipped when it lands.

## A worn item

Applying and removing is a reconcile, not an equip hook. Hooking each one would be one missed call
away from an effect that never comes off. The reconcile takes who is wearing what and makes the
stored constant effects match. Running it twice changes nothing, and every equip path runs it
afterwards.

Removal is exact, because the effects each item applied are recorded per item. A helmet and a
necklace can carry the same `ENCH`, as vanilla robes and circlets do, so removing by source record
would take off the other item's effects too.

The reconcile runs on equip, unequip, and load. An actor that comes into the loaded area also gets
one, on the first frame that finds its actor values, so its outfit's enchantments run before the
first equip. `CastingState` remembers which loaded actors had theirs.

## The worn restriction

It can be asked, but it is not checked when a worn item applies its effects, because checking it
would break vanilla items.

## Fortify effects in damage

So each combat action reads two values, the enchantment one and the potion one, and adds them. They
are not the same value: a worn item moves the first, and a potion the second. Reading one would drop
half the sources. The indices are looked up by vanilla name.

Not read here: `Melee Damage` (34) and `Unarmed Damage` (35) are flat point adds, not
percentages, and `Attack Damage Mult` (154) is the value vanilla perks write. Adding a flat value
into a multiplier would be a different formula.

## Saving

A copy's charge goes in the `ICPY` chunk with the rest of the copy. The worn effect lists, and any
charge kept per base item, go in the `ECHG` chunk ([save chunks](../formats/save-actor-chunks.md)).

## Where it shows

Charge is a fact about an equipped item, so it shows where equipped item details already show: World
> One formatter makes all three lines (name, worn, on-hit, or staff, and `remaining/capacity charge,
> N use(s) left`), so they cannot disagree.

A resolved enchantment depends only on two records, which nothing changes at runtime. So each item's
answer, including "no enchantment", is cached until the item store is replaced. The frame hooks ask
every frame for every equipped weapon and the bow.
