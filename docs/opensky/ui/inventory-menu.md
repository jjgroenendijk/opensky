---
type: Subsystem
title: Inventory menu
description: How OpenSky builds the inventory row list, feeds the vanilla movie, orders its calls, and runs
  the equip and drop actions.
tags: [engine, ui, menu, swf, inventory, scaleform]
---

# Inventory menu

The vanilla movie's lists, tabs, and keys are on [the Skyrim
page](../../skyrim/ui/inventory-menu.md).

This menu is a [menu mode](menu-mode.md) consumer. Like the [system menu](system-menu.md),
it works with no install, renderer, or movie. Only the movie layer needs them.

This menu fills the inventory list data that the [ActionScript scope](../decisions/swf-as2-scope.md)
decision left for later: `_CategoriesList`, `EntriesA`, and `iSelectedIndex`.

## Row list

The row list is built from the player's inventory state and the item index (see [runtime
state](../saves/runtime-state.md)). A row has the item's FormID, name, count, weight, value,
equipped flag, and record type.

Three rules are choices, not results:

- Gold is a readout, not a row. The inventory stores money as a normal `MISC` stack, so as a row it
  would show "Gold001". It still counts toward carried weight. Hiding the row is a display choice,
  not an accounting one.
- An item no loaded plugin describes still gets a row, named by editor ID or FormID. The player
  really carries it, and hiding it would lose it.
- Rows sort by name, then FormID. So two items with the same name always have the same order.

Without a plugin
that sets a tab's string setting, the tab keeps OpenSky's English name.

## List data

A filled soul gem's row carries `soulLVL`, the soul's name. An empty gem's row leaves it out.

OpenSky writes
one plain object per row into `EntriesA`: `text`, `index`, `count`, `weight`, `value`, `equipped`,
`equipState`, `favorite`, and `enabled`.

OpenSky
sends 2 for the item in the left hand, 4 when a second copy is in the right hand, 3 for any other
worn weapon, 1 for anything else worn, and 0 for the rest. A two-handed weapon gets 3; which icon
the game shows for it is not confirmed ([unverified values](../unverified-values.md)).
The magic menu sends a readied spell's hands the same way, and `negativeEffect` for a harmful
effect on the player.

The tabs come from the engine. OpenSky gives each tab its own bit, `1 << index`, and sets
`bDontHide`, so the movie hides no tab and its category indices stay the engine's.

After it writes both arrays, OpenSky calls the category list's own `InvalidateData`, then the
`InvalidateListData` callback. `InvalidateListData` redraws the category list but does not hand
the new array to that list's filter. The filter then matches no row, and the column stays empty.
`InvalidateData` does hand it over, as `SetCategoriesList` does.

An item row has no `filterFlag`. The item list's filter keeps a row whose `filterFlag` is missing or
shares a bit with the selected tab's `flag`. The movie sets that filter only when its centred
category changes, so with a `filterFlag` the rows are hidden after the engine changes the tab. The
engine has already filtered the rows. The cost: the bottom bar's button reads
`filterFlag & entryList[0].flag`, the Favorites bit, to choose between `$Favorite` and
`$Unfavorite`, so it always shows `$Favorite`.

The order of calls matters, and was measured. `InvalidateListData`, a `GameDelegate` callback the
movie registers for itself, rebuilds a list and resets `iSelectedIndex` to -1. A selection written
before it is lost. So OpenSky writes the rows, then calls `InvalidateListData` by name through the
delegate, then sets the selection. Calling it on a display path instead finds nothing.

## Navigation

When the engine writes the category
selection, it also sets the scroll position through the list's `scrollPosition` setter. Otherwise
the large entry stays one row away from the selected one.

After each key, the engine reads the movie's selections. A new category refilters the rows,
and the first row is selected, so the movie's row index is not taken. Otherwise the engine
takes the movie's row. Then it writes the rows again.

A later write fades the card in only while two
panels show.

Activate, drop, favourite and the left hand act only while the item panel shows. Accept on
the category list opens the rows, as right does. With no movie, left and right change the
category in the engine, and up and down move the row.

## Actions

Every change reads the inventory again and writes it to the movie, so weight and gold stay current.

## Bottom bar

[The bar](../../skyrim/ui/item-menu-bar.md) gets one object from `ItemMenuBar`, in the inventory,
container, barter, and magic menus. `ItemMenuBarReader` reads the player for it each time the rows
are read again. The movie draws the texts and meters.

`WornGear` holds the damage and rating of what the player wears, and works out the number in
brackets for the selected row. The item card carries it to the movie.

## Refused actions

`ItemRefusalRule` refuses the actions of [the Skyrim
page](../../skyrim/ui/inventory-menu.md#refused-actions) with a HUD notice. Which actions refuse
when is OpenSky's reading of the settings' words.

## Quest items

In `openskycli game state`, a quest item reads `[quest]` on its row and "quest item" on its item
card.

The game marks one reference as the quest item. OpenSky's inventory counts items by base form,
so every copy of the alias reference's base is a quest item while the alias holds it.

## Quantity

OpenSky's own prompt is permanent, because the game always has its movie and names no other
prompt. Without a movie, the engine shows its own prompt with the same start and limits. Left and
right change the count by 1, and down and up by 10, which is OpenSky's own step. Accept or R drops
that many, and cancel drops none. A movie that ignores `DropItem` also falls back to this prompt.

## Favourites and hotkeys

A favourite is saved per player in the `FAVS` chunk
([actor chunks](../formats/save-actor-chunks.md#favs-favourites)).

## Item card

OpenSky sends the card to the movie after each change it writes to the lists.

### Recharging

OpenSky then sends a card of type `ICT_LIST` (14) with
`name` set to `sChooseSoulGem` ("Choose Soul Gem to Use"), `currentCharge` in percent, and
`listItems`: one object per filled soul gem the player carries, with `text`, such as
"Grand Soul Gem (Petty)", and `chargeAdded` in percent. A press on a row calls
`ItemCardListCallback` with its index, and that gem recharges the weapon as described in
[item enchantments](../magic/item-enchantments.md#recharging). With no filled gem, the HUD shows
`sNoChargeItems` ("No items to charge enchantment") instead. A worn piece has no charge, so
only weapons and staves offer it. Where the game puts the title is not confirmed.

## Item preview

The selected row's model stands beside the list, as the [game's
rules](../../skyrim/ui/item-preview.md) say. The cursor goes to the movie, which reports with
`StartMouseRotation` and `StopMouseRotation` while the button is held on the item. The look
sensitivity setting scales the turn by the mouse, and its middle is the game's 0.0125. With a
movie, the movie decides when the model shows: the last `UpdateItem3D` call shows it or hides it.
Without a movie, the selected row always shows.

The renderer draws the model where it draws the [3D book](books.md): over the finished picture and
the menu movie, in a thin slice of depth near the camera, with the interface camera, the item light,
and the world's ambient colours. A model that fails to load draws nothing.

The container, barter, gift, magic, and crafting menus use the same code, with the place, the light,
and the controls that the game gives each of them. In the magic menu, and for an effect of the
enchanter, the model is drawn before the menu movie, so the movie covers it.

C, or a press of the right stick, zooms. The menu then calls the movie's `ToggleMenuFade`, and no
key reaches the menu until the movie's `bFadedIn` is true again, but Cancel zooms out. The wheel
goes to the movie, which scrolls the list under the cursor, or answers with `ZoomItemModel`
when the cursor is over the item.

`openskycli game input press itemZoom` zooms, and `game state menu` shows `itemPreview` for each of
these menus: the `model` on screen and its `zoom`, 0 to 1.

## Gift menu

The other arguments follow
the [CK wiki](https://ck.uesp.net/wiki/ShowGiftMenu_-_Actor):

| Argument | Default | What OpenSky does |
| --- | --- | --- |
| `apFilterList` | `None` | Shows only an item that is in the list, or that has a keyword in the list |
| `abShowStolenItems` | `false` | Hides stolen copies unless it is true |
| `abUseFavorPoints` | `true` | Ignored, as in the game |

The script waits until the menu closes, and then gets the gold value of all moved items. The menu
moves one item for each pick.

The container and barter menus reuse this row list and list code, one pane per side
([barter](../items/barter.md)).
