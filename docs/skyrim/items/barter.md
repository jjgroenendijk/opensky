---
type: Game Behaviour
title: Container and barter menus
description: "How the game prices a trade and limits a follower trade, and what the container and barter menu movies contain."
tags: [engine, ui, menu, swf, inventory, barter, scaleform]
---

# Container and barter menus

`containermenu.swf` and `bartermenu.swf` are two skins on one vanilla class. Both come from
`ItemMenu`, both import the same list parts as `inventorymenu.swf`, and both place their lists at
the same paths. What differs is the price.

`Actor.OpenInventory` opens the container menu on a living actor's own items, the way a
follower's trade does. The actor uses the same holder as a corpse search. Without
`abForceOpen`, only an actor a script made a teammate with `SetPlayerTeammate` opens.

## A follower's trade

UESP "Skyrim:Followers" (<https://en.uesp.net/wiki/Skyrim:Followers>) gives two limits on a
follower's own items:

- Its default apparel stays with it. A take that would leave fewer copies than its default
  outfit gives shows `sTeammateCantTakeOutfit`. An extra copy may go, as UESP's note on
  identical armour shows. [Take All](#take-all) does not work in a follower's trade.
- A gift past its `CarryWeight` actor value shows its name and `sTeammateOverencumbered`
  ("can't carry any more."). An item fits when it weighs 0 or less, or when the weight carried plus
  one piece is not above the limit. A stack is cut to the number that fits, rounded down.

The gift menu has the same weight limit: a gift the receiver cannot
carry shows `sItemTooHeavy` ("The item is too heavy to carry.") and stays with the player.

The trade list hides the outfit's copies, as the game does; an extra copy shows.
`sTeammateCantGiveOutfit` ("Your teammate already owns that armor.") is not used.

The game program defines both messages, `sTeammateCantGiveOutfit` and `sTeammateCantTakeOutfit`,
but no part of it reads either one. So the game never shows them, and hiding the outfit rows is
what keeps the outfit with the follower. A follower's quest items are also left out of its list.

## The price formula

From UESP "Skyrim:Speech", section "Prices" (<https://en.uesp.net/wiki/Skyrim:Speech#Prices>):

```text
price factor = fBarterMax - (fBarterMax - fBarterMin) * min(skill, 100) / 100
buy price    = round(value of item * buy price modifier * base price factor)
sell price   = round(value of item * sell price modifier / base price factor)
```

`fBarterMax` defaults to 3.3 and `fBarterMin` to 2.0. A skill above 100 has no effect. Two caps
apply: the sell price is at most `value * fBarterSellMax`, and the buy price is at least
`value * fMinBuyMult`, 1.05 in `Skyrim.esm`. No plugin sets `fBarterSellMax`; the default the
[Creation Kit settings list](https://ck.uesp.net/wiki/Category:Settings) gives is 0.95. UESP gives
the sell cap as `value * 1.00`; the settings list is the game's own value. Neither cap binds at
vanilla settings.

The same page lists results the code is tested against: a factor of 3.3 at Speech 0, 3.10 at 15,
and 2 at 100, and a sell factor of 0.322 at 15.
The value is the game value: an enchanted weapon or armour adds its enchantment to the record's
value. UESP's WEAP and ARMO pages:

```text
weapon value = value + floor(fEnchantmentPointsMult * EAMT + fEnchantmentEffectPointsMult * cost)
armour value = value + floor(cost + 0.5)
```

`fEnchantmentPointsMult` is 0.12 and `fEnchantmentEffectPointsMult` 8. The cost is the
enchantment's exact calculated cost, or the authored one when it has manual cost. The inventory, the
item card, theft, and pickpocket experience read the same value.

Tempering multiplies only the record's own value, by `1 + (quality - 1) / (fHealthDataValue6 - 1)`,
with the fraction dropped. `fHealthDataValue6` is the quality of Legendary, 1.6. The enchantment part
is added after that and is not multiplied. When the record's part is 0, the enchantment adds nothing
and the value is 0. Example: a Legendary sword of 25 gold with an enchantment part of 608 is worth
`25 x 2 + 608 = 658`.

At vanilla settings the caps never apply, because the factor stays between 2.0 and 3.3. They
apply once a plugin sets `fBarterMin` below 1.05.
On the local install both settings come from `Skyrim.esm`, and the factor at Speech 15 is 3.105.
An iron cuirass worth 125 costs 388 to buy and sells for 40.

## Payment

The total of a trade is the rounded unit price on the item card x the count. A buy is refused with
`sItemTooExpensive` when the player has less gold than the total. A sale pays the total, but never
more than the merchant has. Example: 3 items at 40 gold each cost 120 gold, and a player with 119
gold cannot buy them.

A trade gives Speech experience once
([skill advancement](../progression/skill-advancement.md#trades)).

## Selling for less

UESP "Skyrim:Merchants": "you'll be given the option to
sell the item for less gold (or none if the merchant has run out of gold), or back off".

On the quantity and confirm questions, `ENTER` accepts and `TAB` cancels. The movie answers through
its own code:

| Movie | Answer | Arguments |
| --- | --- | --- |
| `containermenu.swf` | `ItemTransfer` | the amount, and whether the container side is shown |
| `bartermenu.swf` | `ItemSelect`, from `doTransaction` | the amount, the card's value, and whether the merchant's side is shown |

Both movies call `QuantitySliderOpen(true)` when a card sub-menu opens and
`QuantitySliderOpen(false)` when it closes. The barter movie calls it for the confirm message too.
Worked example on the install: a container stack of 8 with two presses of left sends
`ItemTransfer(6, ...)`.

`ContainerMenu.StartItemTransfer` takes a whole stack of weightless items from a container with no
slider. Arrows, bolts, and lockpicks are [weightless](inventory-equipment.md#items-with-no-weight)
outside Survival Mode.

`BarterMenu.onQuantityMenuSelect` asks its own question when the amount times the card's
value is more than its `iVendorGold`, with the text from `GetRawDealWarningString`.

Reading a book from the container's list opens the same slider for more than 5 books with weight,
but takes nothing ([books](../ui/books.md#from-a-menu)).

## The item card

Both movies show the selected row's item card, the same card the inventory menu shows. A row
for one copy of an item, such as an enchanted sword the player made, shows that copy's name and
value. The barter movie scales the card's value by `fBuyMult` or `fSellMult` itself, in
`UpdateItemCardInfo`.

The [bottom bar](../ui/item-menu-bar.md) shows the player's numbers and the difference the item would
make.

## Take All

Take All is R on the keyboard. It works while a tab on the container's side is open, for containers
and corpses, owned ones too. It does nothing while the player picks a pocket or trades with a
follower, and its button has no text there. On the player's side the same key stores the selected row.

- It moves every row on the container's side, not only those of the open tab, and each stack whole.
- It does not test the weight, so the player can become overencumbered.
- Stolen items are taken too. The theft is reported once, with their whole value, when the menu
  closes.
- Each row plays its pick-up sound. A row that cannot move ends the rest.
- The menu then always closes, with the container's close sound, even when nothing moved.

Taking the last item by hand does not close the menu. The container's tab stays with an empty list.

## The first tab and row

The menu opens on the container's own tab with the item panel open and its first row selected. An
empty container opens the same way, with no row and no item card.

After an item moves, the selection keeps its place in the list, or goes to the nearest row when that
place is gone. A kind tab with no items left disappears. The selection stays on its tab when that
still exists, and else goes to the tab now at that place, or the last one.

## The movie contract

Both movies place `InventoryLists_mc`, `ItemCard_mc`, and `BottomBar_mc` as imported characters, so
they need the cross-movie import merge: 3 source movies, 675 characters, 3 placeholders bound, 0
unresolved for each ([SWF
imports](../formats/swf-display-list.md#importassets-57-and-importassets2-71)).

| Thing | Path |
| --- | --- |
| Menu (`ContainerMenuObj` or `BarterMenuObj`) | `/Menu_mc` |
| Category list | `/Menu_mc/InventoryLists_mc/CategoriesListHolder/List_mc` |
| Item list | `/Menu_mc/InventoryLists_mc/ItemsListHolder/List_mc` |
| Player gold | `/Menu_mc/BottomBar_mc/PlayerInfoCard_mc/PlayerGoldValue` |
| Carry weight, container menu only | `/Menu_mc/BottomBar_mc/PlayerInfoCard_mc/CarryWeightValue` |
| Merchant gold | `/Menu_mc/BottomBar_mc/PlayerInfoCard_mc/VendorGoldValue` |

The lists are `Shared.BSScrollingList` instances, with `EntriesA` and `iSelectedIndex`.

### Categories and sides

The movie owns the category list, the focus, and the side, as in the [inventory
menu](../ui/inventory-menu.md#navigation), because the lists are the same imported part. One
category list holds both owners' tabs with a divider between them ([the tabs of each
menu](../ui/inventory-menu.md#item-kinds-and-tabs)). A selected tab before the divider shows the
container's or merchant's items, and one after it shows the player's.

Measured on both installed movies, run outside the game with the tabs "Chest", the
divider, "Player", "WEAPONS", and "APPAREL" from `SetCategoriesList`:

| Keys, from the open item panel | Selected tab | Focus |
| --- | --- | --- |
| Left | 0, "Chest" | The category list |
| Left, down | 2, "Player": the selection steps over the divider | The category list |
| Left, down, down | 3, "WEAPONS" | The category list |
| Left, down, up | 0, "Chest" | The category list |
| Left, down, right | 2, "Player" | The item list |

Enter on the category list opens the item panel, as right does.

### The barter part

`BarterMenu` defines five properties on its menu instance. Read back after start-up:
`fBuyMult = 1.0`, `fSellMult = 1.0`, `iPlayerGold = 0.0`, `iVendorGold = 0.0`,
`iConfirmAmount = 0.0`. It also has `SetBarterMultipliers(afBuyMult, afSellMult)`.

The movie turns a row's `value` into the shown price with them: `floor(value × fBuyMult + 0.5)`, at
least 1, to buy, and `floor(value × fSellMult + 0.5)` to sell.

`BottomBar.SetBarterInfo(aiPlayerGold, aiVendorGold, aiGoldDelta, astrVendorName)` moves the
player info card to its `Barter` frame. `VendorGoldValue` is placed by that frame and does not
exist before it. That is why the container movie has no vendor gold field at all. The gold delta
is 0: it is what a pending transaction would move. The barter movie updates it itself while its
quantity slider moves.

### Engine calls

Each movie's constant pool gives its engine calls:

| Call | Movie |
| --- | --- |
| `CloseMenu`, `ItemSelect`, `QuantitySliderOpen` | Both |
| `ItemTransfer`, `TakeAllItems`, `EquipItem` | `containermenu.swf` |
| `ShowRawDealWarning`, `GetRawDealWarningString` | `bartermenu.swf` |

The only vanilla string behind a barter warning is `sNotEnoughVendorGold`, "Transaction value: %d
gold. Vendor only has %d gold.". The first number is the transaction value that the movie passes in,
and the second is the vendor's gold. After a yes, the sale pays the smaller of the total and the
vendor's gold. That warning belongs to the original's "sell for less" flow. A
purchase the player cannot pay for shows `sItemTooExpensive`, "You don't have enough gold.".

Each movie, with a two-sided inventory, one navigation step, and one transaction from each side:

| Measure | `containermenu.swf` | `bartermenu.swf` |
| --- | --- | --- |
| Display nodes | 375 | 361 |
| Faults | 0 | 0 |
| Unimplemented opcodes | 0 | 0 |
| Unhandled bridge calls | 0 of 44 | 0 of 50 |
