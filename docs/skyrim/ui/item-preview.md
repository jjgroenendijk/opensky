---
type: Game Behaviour
title: Item preview
description: The 3D model beside the item list - which model each menu shows, where it stands, its
  size and turn, its light, when it is drawn, and how the player turns and zooms it.
tags: [engine, ui, menu, inventory, rendering]
---

# Item preview

The item menus show the model of the selected item. The player can turn it, and in some menus
zoom it. All of them share one preview, so this page holds for each menu, apart from the
differences in the next section.

## In each menu

| Menu | Place and size | Point light | Turn by the player | Zoom | Over or under the menu's movie |
| --- | --- | --- | --- | --- | --- |
| Inventory, container, barter, gift | [Place](#place) and [Scale](#scale) | Yes | Yes | Yes | Over |
| Smithing, tempering, alchemy, cooking | The same | Yes | Yes | No | Over |
| Enchanting, but not its effect list | The same | Yes | Yes | No | Over |
| Enchanting, the effect list | [By the model's own origin](#place-by-the-models-own-origin) | Yes | No | No | Under, until a preview of the enchanted item exists |
| Magic | [By the model's own origin](#place-by-the-models-own-origin) | No | No | No | Under |

## Which model

| Item | Model |
| --- | --- |
| Book | The static that its inventory art, `INAM`, names |
| Weapon | The static that its first-person model, `WNAM`, names |
| Spell, shout, and similar | Its menu display object, `MDOB` |
| Anything else | Its own model |

The crafting menus choose the item like this:

| Menu | Item |
| --- | --- |
| Smithing, cooking | The item that the selected recipe makes |
| Tempering | The selected item. While one is being worked on, that one stays |
| Alchemy | The selected ingredient. Once the chosen ingredients give a potion, the potion shows, and the selection no longer changes the model |
| Enchanting | The selected item or soul gem. For an effect, the menu display object of its costliest magic effect. Once a preview of the enchanted item exists, that stays, but the disenchant list always shows the selected item |

A menu keeps the last 7 models, and drops them when it closes. It keeps them by the record that
supplies the model, so two copies of an item share one. When the player selects one of them again,
it comes back with the turn that the player gave it.

## Scene

The game has one interface scene with one camera. The item preview, the [book](books.md), the race
menu, the skills menu, and the lockpicking menu each put their own models in it. The scene is not
the world: its camera stands at (0, 0, 0) and looks along -Y, with +Z up, so screen right is -X.
[Books](books.md#placement-and-lights) gives the view's width and its near and far planes. They are
worked out once, when the scene is made, and opening a menu does not change them.

## Place

The centre of the model's bounds stands at a fixed point. The model's own origin does not.

| Screen width over height | X | Y | Z | Base scale |
| --- | --- | --- | --- | --- |
| Up to 4:3 | -38 | -500 | 16 | 1.87 |
| Wider | -29 | -500 | 12 | 1.5 |

## Scale

`scale = base scale × (12.5 ÷ radius of the model's bounds) × marker zoom × screen factor`

- The radius is measured once, when the model is loaded and before this scale is set. So every
  model gets about the same size on the screen. A radius of 0 makes this part 1.
- The marker zoom is the zoom number of the model's inventory marker, and corrects that size.
  Without a marker it is 1.
- The screen factor is 1 up to 16:9. On a wider screen it is 16:9 divided by the screen's own
  ratio. Example: at 32:9 it is 0.5.
- The sign of the result is dropped.

## Place by the model's own origin

The magic menu puts the model's own origin at a fixed point, not the centre of its bounds. It also
leaves the radius out: `scale = base scale × marker zoom × screen factor`.

| Screen width over height | X | Y | Z | Base scale |
| --- | --- | --- | --- | --- |
| Up to 4:3 | 34.7 | -500 | 8 | 1.87 |
| Wider | 26 | -500 | 6 | 1.75 |

X is positive here, so the model stands on the left of the screen.

The effect list of the enchanting menu uses the model's own origin and leaves the radius out too,
but it keeps the point and the base scale of the inventory.

## Turn at rest

The turn comes only from the inventory marker in the model file, `BSInvMarker`
([NIF extra data](../formats/nif-extra-data.md)). It has three angles, in thousandths of a radian.
They count like the X, Y, and Z angles of a placed reference, with the same signs and order. Without
a marker there is no turn. No record field sets it.

## Turning

- The item turns around the centre of the model's bounds. The two axes are fixed to the view.
- Sideways input turns it about the vertical axis. Up and down input tilts it about the sideways
  axis.
- There are no limits, and the turns add up.
- Light items, such as torches, do not turn. Models in the magic menu and on the enchanting
  menu's effect list do not turn either.

**Mouse.** It works only while the button is held on the item; the movie starts and stops this. The
near side follows a sideways move.

| Move | Turn in radians | At the default sensitivity, 0.0125 |
| --- | --- | --- |
| Sideways | count × sensitivity | 0.716 degrees a count |
| Up and down | count × 50 × frame time × sensitivity × 0.85 | About 0.51 degrees a count at 60 frames a second |

So the tilt depends on the frame rate and the sideways turn does not. The invert Y option flips only
the tilt by the mouse.

The near side follows an up or down move too: a move up takes it up. The item never turns on its
own.

**Stick.** Only the larger of its two axes acts in each frame. The turn is 3 radians (172 degrees) a
second at full stick. The near side follows the stick. No curve, no sensitivity, and no invert
option are used.

After each turn that is carried out, one for each mouse move or stick input, the game calls the
inventory movie's `ItemRotating` without arguments. A refused turn, such as one of a torch, sends
no call. The movie then plays the clip of its zoom button hint forward. The hint shows only with a
gamepad. The container, barter, gift, and crafting menus get no such call.

## Zoom

The zoom is a switch. One press runs it all the way in, and the next press runs it all the way
out. It runs from 0 to 1 and back at 1.5 a second, so it takes 0.67 s each way, without easing. At 0
the item stands as the table under Place says. At 1 its centre stands at (0, -500, 0), and the base
scale is 2.25. The place and the base scale both go in a straight line with the zoom. The other
factors of the scale stay.

| Device | Input | Effect |
| --- | --- | --- |
| Keyboard | `Item Zoom` of the control map's `Item Menus` part: C | Switches the zoom |
| Gamepad | `Item Zoom`, button value `0x0080` | Switches the zoom |
| Mouse | The wheel, with the pointer over the item's turning area | One step up zooms in, only from 0. One step down zooms out, only from 1 |
| Keyboard, gamepad | `Cancel` | Zooms out, only when fully zoomed in |

- A press while the zoom moves is ignored. So is one when no model shows, when the model is hidden
  or still loads, and when the item is a torch or another carried light.
- The wheel goes through the movie. The movie sends the step with `ZoomItemModel`, 1 or -1. It does
  so when the item list can take input, and for a step down also while the menu is faded out.
- Each zoom that starts also switches the movie's fade, with `ToggleMenuFade`. A zoom in fades the
  menu out, and the movie turns off the input and the selection of both lists. A zoom out fades it
  in, and the lists work again when that fade ends.
- While the zoom moves, the menu passes no normal input to the movie. While the menu is faded out,
  the movie ignores its keys, so `Cancel` does not close the menu. A second press does, after
  the menu has faded in.
- The zoom does not change with the model. It is 0 each time a menu opens, and closing the menu
  removes the model without a run back.

The inventory, container, barter, and gift menus have the zoom. The magic, crafting, and favourites
menus do not.

## Light

- One point light at (100, -350, 100), with colour (0.98, 0.95, 0.83), dimmer 1.75, and radius 400.
  It stands between the camera and the item, to the left and above on the screen. It does not move
  with the item or the zoom. The magic menu does not have it.
- Its strength follows the game's rule for a point light: the colour times the dimmer, times the
  angle to the surface, times `1 − (distance ÷ radius)²`, and 0 beyond the radius.
- The ambient colours, for six directions, that the world's surfaces get at that moment: those of
  the current weather, or of the interior cell. No scale is applied to them. A face gets the mean of
  the six colours plus half the difference of its own pair
  ([surface shading](../rendering/surface-shading.md)). Up in the world is also up for the item. So
  an item looks brighter outdoors by day than in a dark cave.
- No directional light, no shadows, and no fog.

## Order in the frame

The game draws the item onto the finished picture, after every
[image space](../rendering/image-space.md) step of the world. So tone mapping, bloom, tint,
contrast, and fades do not change the item. When temporal anti-aliasing is on, it runs once more
over the picture after the item.

The item's colour does not get the world's [output scale of
1/1.2](../rendering/surface-shading.md#output-clamp). It is the lit colour, clamped to 1 per
channel.
