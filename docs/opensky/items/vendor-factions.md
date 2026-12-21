---
type: Subsystem
title: Vendor factions
description: How OpenSky finds the vendor faction, restocks a merchant chest, moves goods and gold in a trade, and opens barter from dialogue.
tags: [engine, inventory, barter, factions]
---

# Vendor factions

The game's rules are on [the Skyrim page](../../skyrim/items/vendor-factions.md). The record fields
are on the [factions](../ai/factions.md) page. The menus are on the
[container and barter menus](barter.md) page.

## Offers services

`VendorCoordinator` keeps each actor's last try with its second and the actor's cell. A chosen
faction stands until the actor is seen in another cell. `PackageCoordinator` keeps where each actor
stood when its current package was picked, and a `PLVD` type 2 rule reads that point. An editor
location or a package start that the world cannot place fails the rule.

When no faction holds, the barter menu opens with all of the player's items and no rows on the
vendor's side, and the log names the reason of the first faction. A merchant chest that no plugin
places opens no menu.

## Restocking

The time each chest was stocked is the `vendorRestock` world-state component, which a save stores
in the `VRST` chunk ([world chunks](../formats/save-world-chunks.md)).

## Stock, gold, and what a vendor takes

OpenSky follows these rules. A buy takes the chest's copies first, then the vendor's own; a sale
puts the item in the chest and pays from the chest's gold first, then the vendor's own. The
vendor's own side leaves out what it wears.

## The list

A faction with no list is read as no keyword limit.

## Fences

OpenSky reads the "Only Buys Stolen Goods" flag as "also buys stolen goods", for the reasons on the
Skyrim page.

A vendor that is not a fence refuses a sale that would reach stolen copies. Honest copies are
sold first, so a player with both kinds can still sell the honest ones.

A container chosen by hand as a merchant keeps each item's stolen state.

## The chest

A player trading in person mostly has the chest loaded. A chest in a cell that is not loaded trades
from its plugin placement: its stock comes from its base container, and it restocks on the same
clock as a loaded one.
