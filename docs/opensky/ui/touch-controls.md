---
type: Subsystem
title: Touch controls
description: How fingers play the game and use its menus on the iPhone, with the layout, the gestures of
  each menu, and the keyboard.
tags: [ui, input, touch, ios]
---

# Touch controls

Skyrim SE has no touch input, so the layout and the gestures are OpenSky's own. Everything a finger
does becomes an action or a menu event that a key, a mouse, or a gamepad also sends. No game rule
knows about touch.

## In the world

- The left part of the screen is the stick. It starts where the thumb lands, and its ring follows a
  thumb that goes past it. The speed grows from the dead zone to the ring. Its value adds to a
  gamepad's stick.
- A finger anywhere else looks around. So does a finger that slides off a button, so the player can
  aim while a bow is drawn.
- A button sends its press when the finger lands and its release when it lifts. The game then
  decides on a power attack, a charged spell, or the words of a shout, as it does for a key.
- Sprint stays on until the stick is let go, because both thumbs are busy.
- The menu button at the top left opens the row with the menus, the wait, the camera, and the quick
  save.
- The same row has Graphics. It opens the [graphics page](../decisions/ios-app.md#graphics) over
  the game.
- The buttons stay inside the safe area, and clear of the compass and the three bars.

`TouchStick` has the stick and `WorldButtonsView` the places of the buttons.

## On a menu

`TouchMenuPlan` gives each menu a style and the buttons beside it. `TouchMenuGesture` turns a
finger into events by that style.

| Style | Tap | Drag |
| --- | --- | --- |
| List | clicks the row | moves the selection, up, down, or sideways |
| Items: bag, containers, trade, magic, crafting | selects the row; a second tap uses it | on the list scrolls; on the item turns it |
| Character creation | clicks the row | sideways moves a slider; on the character turns the head |
| Map | clicks the marker | moves the map |
| Lockpicking | nothing | sideways turns the pick |
| Loading screen | nothing | turns the model |
| Movie | skips it | nothing |

A tap first moves the cursor to the finger, because the menus take a click only under the cursor.
After a tap on the map the cursor goes back to the middle, because a cursor at the edge moves the
map.

Two fingers zoom and turn the map. On an item they switch the close view on and off.

The buttons cover what a tap cannot say: which hand to equip, drop, favourite, take all, the local
map, and holding the lock.

## Text

The keyboard opens while a menu asks for a name, and closes with the field. The bar over the keys
repeats the text, because the keyboard covers the lower half of the screen. Return confirms.
Cancel, or Escape on a connected keyboard, leaves the field.
