---
type: Game Behaviour
title: Inventory menu
description: The player inventory menu in the vanilla movie - its categories, the list data inventorymenu.swf
  reads, navigation, the equip and drop actions, quest items, and the item card.
tags: [engine, ui, menu, swf, inventory, scaleform]
---

# Inventory menu

The inventory menu lists what the player carries, filters it by category, and equips, unequips,
drops, or uses the selected row. It shows itself through the vanilla `Interface\inventorymenu.swf`
movie.

## Row list

A non-playable weapon or ammunition, such as a creature's claws, gets no row, and unequipping
one is refused ([refused actions](#refused-actions); <https://ck.uesp.net/wiki/Weapons>).

Categories group items by record type, in the vanilla tab order: Favorites, All, Weapons (`WEAP`
and `AMMO`), Apparel, Potions, Scrolls (`SCRL`), Food, Ingredients, Books, Keys (`KEYM`), and Misc.
Favorites takes the rows the player marked, of any type. Food takes the `ALCH` records with the food
flag, and Potions takes the rest, poisons included. Misc also holds soul gems (`SLGM`), alchemy
apparatus (`APPA`), and lights that can be carried, such as torches (`LIGH`). A potion with the
forge keyword goes under Misc too. This matches the game's `filterFlag` for each item kind
([item kinds and tabs](#item-kinds-and-tabs)). The order is the one the game shows. The movie
does not define it: `InventoryDefines` holds no category list ([list data](#list-data)). An item
of unknown type shows under Misc, so All is not the only way to find it. The menu opens on All, as
the game does.

Each tab takes its name from a string setting: `sFavorites`, `sAllItems`, `sWeapons`, `sApparel`,
`sPotions`, `sScrolls`, `sFood`, `sIngredients`, `sBooks`, `sKeys`, and `sMisc`.

## Imported parts

`inventorymenu.swf` places `ItemCard_mc`, `InventoryLists_mc`, and `BottomBar_mc`, but defines none
of them. They come from three movies under `Inventory components/`. Without merging those movies in,
the menu has no list at all. See [SWF display list
imports](../formats/swf-display-list.md#importassets-57-and-importassets2-71).

## List data

These paths were read from the installed movie. All three lists come from the imported parts.

| Part | Path |
| --- | --- |
| Menu (`InventoryMenuObj`) | `/Menu_mc` |
| Category list | `/Menu_mc/InventoryLists_mc/CategoriesListHolder/List_mc` |
| Item list | `/Menu_mc/InventoryLists_mc/ItemsListHolder/List_mc` |
| Gold | `/Menu_mc/BottomBar_mc/PlayerInfoCard_mc/PlayerGoldValue` |
| Carry weight | `/Menu_mc/BottomBar_mc/PlayerInfoCard_mc/CarryWeightValue` |

Both lists are `Shared.BSScrollingList` objects with `EntriesA` and `iSelectedIndex`.

`InventoryScrollingList.SetEntryText` draws a row from these fields, read from the installed movie:

| Field | What the row draws |
| --- | --- |
| `text`, `count` | The name, with `(n)` after it for more than one |
| `soulLVL` | The soul in a soul gem, in brackets after the name |
| `bestInClass` | The `BestIcon.png` star after the name |
| `negativeEffect`, `isStealing` | The name in red |
| `enabled` | The name in grey when false |
| `equipState` | The equip icon: the frame `None`, `Equipped`, `LeftEquip`, `RightEquip`, or `LeftAndRightEquip` for 0 to 4 |
| `favorite` | The favourite icon, but only when `equipState` is 0 or 1 |

The inventory, container, and barter lists set `bestInClass` each time they are built. One row of
each class gets the star:

| Class | Items |
| --- | --- |
| One-handed | Swords, daggers, war axes, and maces |
| Two-handed | Greatswords, battleaxes, and warhammers |
| Ranged | Bows and crossbows |
| Ammunition | Arrows and bolts together |
| Armour, one class for each body slot | The lowest-numbered slot the piece covers |

- Staves, fists, and all other items never get it, and neither does an item with a damage or rating
  of 0.
- The highest damage or armour rating wins. It is the number the menu shows for the player, rounded
  to the nearest whole number.
- On a tie the higher gold value wins, with tempering and enchantment included. On a full tie on the
  same side, the first row wins. On a full tie between the sides, the player's row wins.
- In the container and barter menus both sides are compared together, so the whole list has one star
  for each class.

Example: the player carries two iron swords worth 25, one tempered to a higher damage. Only the
tempered one gets the star.

Only the container menu sets `isStealing`, true or false on every row. True needs all of these:

- The row is on the container's side.
- The container is a living actor, or a container that is no actor and has an owner. A dead body, or
  a container with no owner, never marks a row, even when a copy inside has its own owner.
- The menu does not show a teammate's inventory, and no script forced it open with `OpenInventory`.
- The player may not take the item freely.

The owner is the first of these: the copy's own mark, the living actor, the container's owner. The
item is free when the owner is the player, or a faction the player is in at any rank, or when a
friend in the owner faction allows it, or when the owner is an NPC and its relationship rank with
the player allows it. The rank sets a limit on the gold value of one copy, and a value equal to the
limit is allowed:

| Rank | Game setting | Limit |
| --- | --- | --- |
| Friend | `iFavorFriendValue` | 25 |
| Confidant | `iFavorConfidantValue` | 50 |
| Ally | `iFavorAllyValue` | 100 |
| Lover | `iFavorLoverValue` | 500 |

The numbers of `equipState` are the `ES_` constants of `InventoryDefines`: `ES_NONE` 0,
`ES_EQUIPPED` 1, `ES_LEFT_EQUIPPED` 2, `ES_RIGHT_EQUIPPED` 3, and `ES_BOTH_EQUIPPED` 4. The rows
send 2 for the item in the left hand, 4 when a second copy is in the right hand, 3 for any other
worn weapon, 1 for anything else worn, and 0 for the rest. A two-handed weapon gets 3; which icon
the game shows for it is not confirmed (unverified values).

`InventoryDefines` holds no category list. It names the item card pages (`ICT_`), the equip states
(`ES_`), and `QUANTITY_MENU_COUNT_LIMIT`, 5. The tabs come from the game, as below.

A category row also needs a `flag`. `InventoryLists.SetCategoriesList` builds each category as
`text`, `flag`, `bDontHide`, `savedItemIndex`, and `filterFlag`, and a `flag` of 0 makes the row a
divider, which draws no name.

Gold and carry weight are text fields on the player info card, not properties of the bottom bar.
They are set with the GFx `SetText` extension.

## Item kinds and tabs

In the game each item row carries a `filterFlag`, a bit chosen by the item's kind. The movie fills
each tab, All and Favorites included, from these bits; the game has no list for them.

| Item kind | `filterFlag` |
| --- | --- |
| Weapons and ammunition | 2 |
| Armour and clothing | 4 |
| Potions that are not food | 8 |
| Scrolls | 16 |
| Food: a potion with the food flag | 32 |
| Ingredients | 64 |
| Books | 128 |
| Keys | 256 |
| Anything else: gold, soul gems, lockpicks, torches, misc items | 512 |

A potion that is not food goes to 512 when it has the keyword in the default object `FORG`, which
`Skyrim.esm` fills with `CraftingSmithingForge`. A row also gets bit 1 when one of its stacks is a
favourite. In the container, barter, and gift menus the other side's rows get the whole value
shifted left by 10 bits, so a bit at 1024 or above marks a row of the other side.

The game sends the tabs as `text`, `flag`, and `bDontHide` triples after one null value. The text
comes from the localized strings. Only an all tab and the divider have `bDontHide` true.

| Tab, English text | `flag`, player side | `flag`, other side |
| --- | --- | --- |
| FAVORITES | 1 | - |
| ALL | 0x3FF | 0xFFC00 |
| WEAPONS | 2 | 0x800 |
| APPAREL | 4 | 0x1000 |
| POTIONS | 8 | 0x2000 |
| SCROLLS | 16 | 0x4000 |
| FOOD | 32 | 0x8000 |
| INGREDIENTS | 64 | 0x10000 |
| BOOKS | 128 | 0x20000 |
| KEYS | 256 | 0x40000 |
| MISC | 512 | 0x80000 |

Each menu sends its own list:

- Inventory: Favorites, then the player block, whose all tab reads ALL.
- Barter: the merchant's block with the merchant's name on its all tab, a divider (`""`, 0, true),
  then the player's block under the player's name.
- Container: when a follower's items are exchanged, the container's whole block under its name;
  otherwise one tab with the container's name and flag 0xFFC00. Then the divider and the player's
  block under the player's name.
- Gift: one block, the player's when the items come from the player, else the other side's.

The game has no warning for an item with a low value for its weight. The inventory, barter, and
container movies have only the plain value and weight fields.

## Navigation

The movie owns the focus, as in the game. It opens on the category list alone, in the
`ONE_PANEL` state of `InventoryLists_mc`. Every arrow key goes to the movie through the game's
`InputDelegate` step (AS2 input):

| State | Key | What the movie does |
| --- | --- | --- |
| One panel | Up, down | Moves the category selection |
| One panel | Right (`strShowItemsCode`), or Accept | `ShowItemsList`: the item panel slides out, and focus moves to the rows |
| Two panels | Up, down | Moves the row selection |
| Two panels | Left (`strHideItemsCode`) | `HideItemsList`: the item panel closes, and focus goes back to the categories |

The category list is a centred list: it draws the entry at its scroll position large, and its keys
move the scroll position and `iSelectedIndex` together.

The item keys need the `TWO_PANELS` state. The movie's `ShouldProcessItemsListInput` answers
false in any other state, so `DropItem` does nothing. The panel slides out over a few frames,
through state 5, `TRANSITIONING_TO_TWO_PANELS`, and the lists take no keys until the slide ends.
`ShowItemsList` resets the row selection and fades the item card in only when a row is selected.

## Actions

- Activate equips a row, or unequips it if it is equipped. This is the vanilla toggle.
- The right mouse button is `LeftEquip`: it puts a one-handed weapon into the left hand, or
  takes the left-hand weapon off ([the left hand](../items/inventory-state.md#the-left-hand)).
  On any other row it acts as Activate.
- Eating an ingredient also teaches its first effect, and using a poison puts it on the drawn weapon
  ([alchemy](../items/alchemy.md)). Any other row says so and changes nothing.
- R drops the row. A stack of more than five opens the quantity slider first; a smaller one drops
  one copy. The limit is `QUANTITY_MENU_COUNT_LIMIT` in the movie's `InventoryDefines`
  ([quantity](#quantity)).
- Space marks the row as a favourite, or unmarks it. The game uses F.

The movie's own outbound calls, read from `InventoryMenu` in the installed movie:

| Call | Arguments | When |
| --- | --- | --- |
| `ItemSelect` | the hand slot, or none | a mouse press on a row, or the game's `AttemptEquip(aiSlot)` callback; it equips the selected row |
| `ItemDrop` | the amount | after the drop key, see [quantity](#quantity) |
| `QuantitySliderOpen` | true or false | an item card sub-menu opens or closes |
| `UpdateItem3D` | true or false | true when a row is highlighted or the item panel opens, false when it closes |
| `CloseMenu` | none | Tab, or the fade after Tab ends |

`ItemSelect` carries a hand slot, not a row index. The row is always the list's selection.

## Refused actions

The game refuses some actions with a HUD notice, from string settings:

| Action | When | Notice |
| --- | --- | --- |
| Drop | A quest item | `sDropQuestItemWarning` |
| Drop | A key (`KEYM`) | `sNoKeyDropWarning` |
| Drop | The player is in the air | `sNoJumpWarning` |
| Drop | An equipped item while the player attacks | `sDropEquippedItemWarning` |
| Drop | No resident cell to drop into | `sNotEnoughRoomWarning` |
| Use | Eating or drinking a quest item | `sNoEatQuestItem` |
| Equip | While the player attacks | `sAnimationCanNotEquipWeapon`, or `sAnimationCanNotEquipArmor` for armour |
| Unequip | While the player attacks | `sAnimationCanNotUnequip` |
| Unequip | A non-playable item | `sCantUnequipGeneric` |
| Favourite | Not a weapon, armour, ammunition, potion, food, ingredient, or scroll | `sCantHotkeyItem` |

The rule also holds the texts
`sCantEquipGeneric`, `sCanNotEquipWornEnchantment`, and `sCantRemoveWornItem`, for gear the
player's race cannot wear, an enchantment that cannot apply, and a worn quest item moved to a
container.

## Quest items

An item is a quest item while a running quest holds it in a reference alias with the Quest Object
flag ([Quest Alias Tab](https://ck.uesp.net/wiki/Quest_Alias_Tab)). A stopped quest clears its
aliases, so the item is free again. A quest item:

- cannot be dropped, eaten, stored in a container, or sold. Each refusal shows
  `sDropQuestItemWarning`, or `sNoEatQuestItem` for eating.
- stays with the player when a script calls
  [`RemoveAllItems`](../items/inventory-state.md#what-removeallitems-does).
- keeps the inventory of the container that holds it through a [cell reset](../world/cell-reset.md).
- reads no quest field in the vanilla `inventorylists.swf`, `itemcard.swf`, and `inventorymenu.swf`,
  so the movie shows no marker.

## Quantity

The drop key does not decide the count itself. The game calls the movie's `DropItem` callback,
which `InventoryMenu.InitExtensions` registers. The movie then follows these steps:

```mermaid
flowchart TD
    drop[Game calls DropItem] --> ready{ShouldProcessItemsListInput}
    ready -- false --> none[Nothing happens]
    ready -- true --> limit{count above QUANTITY_MENU_COUNT_LIMIT}
    limit -- no --> one[ItemDrop 1]
    limit -- yes --> slider[ItemCard.ShowQuantityMenu count]
    slider --> keys{Key}
    keys -- left or right --> slider
    keys -- Enter --> amount[ItemDrop with the slider value]
    keys -- Tab --> cancel[Slider closes, nothing dropped]
```

`ShowQuantityMenu(aiMaxAmount)` sets the slider's maximum and its value to the stack count, so it
starts at the whole stack. The slider is the item card's `QuantitySlider_mc`. While it is open,
the card's `HandleQuantityMenuInput` reads the keys: `ENTER` accepts and `TAB` cancels. Left and
right reach the focused slider and move it by one. The value is rounded down before it is sent.
Opening and closing the slider calls `QuantitySliderOpen(true)` and `QuantitySliderOpen(false)`.

The game sends left, right, accept, and cancel to the movie while the slider is open. Up and down
do nothing there. Worked example on the install: a stack of 12, three presses of left, then
accept, sends `ItemDrop(9)`.

The container and barter movies use the same slider and the same keys
(barter).

## Favourites and hotkeys

A favourite can be bound
to one of the hotkeys 1 to 8. Binding a key takes it from the item that held it, and unmarking a
favourite frees its key. In play, the number keys 1 to 8 are the input actions `Hotkey1` to
`Hotkey8` ([control map](../formats/controlmap.md)). A hotkey equips its item, or unequips it when
it is equipped. A potion, food, or ingredient is used, and a poison goes on the weapon. A key with
no item, or an item no longer carried, shows a notice and does nothing.

## Item card

The card beside the list describes the selected row. Its fields, the scroll and warmth numbers, and
recharging are on the [item card](item-card.md) page.

## Gift menu

`Actor.ShowGiftMenu` opens `Interface\giftmenu.swf`. The movie uses the same list clips as
the inventory movie. With `abGivingGift` true the list holds the player's items, and each
pick moves one to the actor; with false it holds the actor's items. When the player gives and
`abShowStolenItems` is false, stolen copies are left out. The list of arguments is on the
[CK wiki](https://ck.uesp.net/wiki/ShowGiftMenu_-_Actor).

The game calls the movie in this order:

1. `SetMenuInfo` with two booleans. The first is true when the items come from the player, which
   shows "GIVE GIFT"; false shows "TAKE GIFT". The second says whether favour points are used. The
   game always sends false, so the movie hides the player's part of the bottom bar.
2. The category list. With mouse and keyboard, `ShowItemsList` follows at once.
3. After each moved item, `UpdatePlayerInfo` with one number, then `InvalidateListData`.

The script argument `abUseFavorPoints` has no effect.

The native is latent: it returns when the menu closes. It returns the sum of all moves:

- Each move adds the item's gold value × the count moved. This is the value the inventory shows,
  with tempering and enchantment.
- The sum is positive also when the player takes items.
- When another gift menu already waits, the native returns 0 at once.

Example: the player gives two gems worth 100 each and a dagger worth 10. The native returns 210.

## Item preview

The player can turn and zoom the model of the selected item.

### Turning

- The item turns around the centre of the model's bounds. The two axes are fixed to the view.
- Sideways input turns it about the vertical axis. Up and down input tilts it about the sideways
  axis.
- There are no limits, and the turns add up.
- Light items, such as torches, do not turn.

**Mouse.** It works only while the button is held on the item; the movie starts and stops this. The
near side follows a sideways move.

| Move | Turn in radians | At the default sensitivity, 0.0125 |
| --- | --- | --- |
| Sideways | count × sensitivity | 0.716 degrees a count |
| Up and down | count × 50 × frame time × sensitivity × 0.85 | About 0.51 degrees a count at 60 frames a second |

So the tilt depends on the frame rate and the sideways turn does not. The invert Y option flips only
the tilt.

The near side follows an up or down move too: a move up takes it up. The item never turns on its
own.

**Stick.** Only the larger of its two axes acts in each frame. The turn is 3 radians (172 degrees) a
second at full stick. The near side follows the stick. No curve, no sensitivity, and no invert
option are used.

After each turn that is carried out, one for each mouse move or stick input, the game calls the
inventory movie's `ItemRotating` without arguments. A refused turn, such as one of a torch, sends
no call. The movie then plays the clip of its zoom button hint forward. The hint shows only with a
gamepad. The container, barter, gift, and crafting menus get no such call.

### Zoom

The zoom runs from 0 to 1, at 1.5 a second, so it takes 0.67 s. At 1 the item stands at x 0, y −500,
z 0, with scale 2.25.
