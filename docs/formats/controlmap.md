---
type: File Format
title: Control map
description: The text file interface\controls\pc\controlmap.txt that lists the game's input
  events and their default keys, and how OpenSky reads it.
tags: [format, input, controls, ui]
---

# Control map

`interface\controls\pc\controlmap.txt` lists every input event the game knows, grouped by
context, with its keyboard, mouse, and gamepad inputs. It sits in `Skyrim - Interface.bsa`.
OpenSky reads it for the default keys and never writes it.

Source: the header comment of the install's own file, and the UESP page
"Skyrim:Controls". Confirmed by parsing the installed file.

## Lines

- The file is plain text. A line starting with `//` is a comment.
- A blank line ends a context. The last comment before the first event names the context,
  such as `Main Gameplay` or `Menu Mode`.
- An event line has tab-separated fields. A run of tabs is one separator.

| Field | Meaning |
| --- | --- |
| 1 | Event name, such as `Forward` or `Quick Map` |
| 2 | Keyboard input |
| 3 | Mouse input |
| 4 | Gamepad input |
| 5 | Keyboard remappable: `0` or `1` |
| 6 | Mouse remappable: `0` or `1` |
| 7 | Gamepad remappable: `0` or `1` |
| 8 | Optional group flags, hexadecimal |

## Inputs

| Form | Meaning |
| --- | --- |
| `0xff` | Unmapped |
| `0x11` | One code. A keyboard code is a DirectInput scan code (`0x11` is W) |
| `0x02,0x4f` | Either code |
| `0x1d+0xb7` | Both codes held together |
| `!0,Activate` | The inputs of `Activate` in context 0 |

`Menu Mode` uses the `!0,...` form, so the menu keys follow the gameplay keys.

## Key names

`interface\controls\pc\keyboard_english.txt`, in the same archive, names each key. A line
holds the name, the scan code in hex, and an optional Flash key code, separated by tabs:
`Slash 0x35 191`. Some codes have no Flash code, such as `L-Windows 0xdb`.

The name is also the symbol of the key's button art in the menu movies. The Controls list
of `quest_journal.swf` attaches a clip named `L-Ctrl` or `Slash`, and falls back to
`UnknownKey` with the hex code as its text.

## The Controls list

The pause menu's Controls list shows each `Main Gameplay` row whose keyboard flag is 1, in the
file's order. A row can take a key, and a mouse button where its mouse flag is 1. So the attack
rows are listed too: Right Attack/Block, the left mouse button by default, attacks, and Left
Attack/Block, the right button, blocks. A mouse button is stored as 256 plus its number, as
SKSE's `Input.psc` numbers it, and its button art is `Mouse1` for the left button up to
`Mouse8`. The key name table has no mouse rows. The mouse column also uses `0x8` and `0x9`
for the wheel (`Zoom In`, `Zoom Out`), with the art `Wheel`, and `0xa` for moving the mouse
(`Look`), with the art `MouseMove`. In the gamepad column, `0x000b` and `0x000c` are the
left and right sticks (`Move`, `Look`), with the art `360_LS` and `360_RS`.

Auto-Move walks forward until it is pressed again or Forward or Back is pressed. Toggle Always
Run flips whether the player runs; Run, held, gives the other speed. The install's
`SkyrimPrefs.ini` turns always run on (`bAlwaysRunByDefault=1`).

## Where OpenSky differs

- macOS sends Control-click as a right click, so Sneak moves from Left Control to C.
- The free-fly camera adds Fly Up (X) and Fly Down (V) in an OpenSky context.
- Return, keypad Enter, the arrow keys, and Tab also steer menus.
- While the map is open, its `Map Menu` keys win over `Menu Mode`: P places the custom
  marker, L switches the view, J opens the journal, and E puts the view back on the player.
- A menu reads `Accept`, `Cancel`, `Up`, `Down`, `Left`, and `Right` from `Menu Mode`, and
  `XButton` from `Item Menus`, which points at Ready Weapon. The race menu's Done key is
  `XButton`.
- Jump also reaches a menu, because the skills menu makes a skill legendary with it. No
  menu event in the file names Jump.
- A remap is stored in OpenSky's own settings file by `context|event`. A key taken by
  another event in the same context swaps with it, so no event is left without a key.
- `Shout` (Z by default) is held like Block: a tap shouts one word, a longer hold more
  ([shouts](../engine/shouts.md)).
- `Hotkey1` to `Hotkey8` in the gameplay context reach the inventory favourites, keys 1 to 8 by
  default. The inventory menu marks a favourite with Jump, because no menu event names the
  game's F key ([inventory menu](../engine/inventory-menu.md#favourites-and-hotkeys)).
