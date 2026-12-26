---
type: Game Behaviour
title: Tween menu
description: The menu the Tween Menu key opens over the paused world, its four entries, the calls of its movie, the blur, and the camera.
tags: [engine, menu]
---

# Tween menu

The Tween Menu key (Tab) opens the Tween menu over the paused world. It has four entries:
Skills at the top, Magic on the left, Items on the right, and Map at the bottom. Choosing an
entry hides the Tween menu and opens that menu, as its own key does: the
[skills menu](skills-menu.md), the magic menu, the
[inventory menu](inventory-menu.md), or the map. Tab or Esc shuts it again. In
follower command mode, Tab only leaves that mode ([follower commands](../ai/follower-commands.md)).

A bar along the bottom shows the date line, the player's level, and how far the player is
toward the next level. While a level waits to be applied, the Skills entry reads "LEVEL UP".

## The movie

`Interface\tweenmenu.swf` owns the four entries, their highlight, the arrow keys, the mouse,
and the open and close animations. Read from the movie's compiled actions in the install, the
game calls the root `InitExtensions` and then these `GameDelegate` callbacks:

| Call | Arguments |
| --- | --- |
| `ShowMenu` | none; shows the menu and the bottom bar |
| `StartOpenMenuAnim` | whether a level waits, the date line, the level as text, the level progress from 0 to 100 |
| `StartCloseMenuAnim` | none; plays the close animation |

The movie calls the game back:

| Call | When |
| --- | --- |
| `HighlightMenu(n)` | the arrow keys or the mouse move the highlight |
| `OpenHighlightedMenu(n)` | Enter or a click chooses an entry |
| `OpenAnimFinished` | the open animation ends |
| `StartCloseMenu` | Tab starts the close animation |
| `CloseMenu` | the close animation ends |

The entry number `n` is 1 for Skills, 2 for Magic, 3 for Items, and 4 for Map.

```mermaid
stateDiagram-v2
    [*] --> Opening: Tween Menu key
    Opening --> Open: open animation ends
    Open --> Open: arrow key or hover / highlight the entry
    Open --> EntryMenu: same arrow again, Enter, or click
    Open --> Closing: Tab
    Closing --> [*]: close animation ends
    EntryMenu --> [*]
    note right of Closing: every key and click is ignored
    note right of Opening: blur ISMTween at strength 1.0
```

In the movie, the first press of an arrow key highlights the entry that sits that way, and a
second press of the same key opens it. Enter opens the highlighted entry. Hovering the mouse
over an entry highlights it. A click opens the entry under the cursor, unless something else is
on top of it or the close animation runs. Once the close animation starts, the movie ignores
all input. While a level waits, `StartOpenMenuAnim` gets `true` as its first argument, and the
movie writes `$LEVEL UP` into the Skills entry; the game can set it back to `$SKILLS`. A
werewolf cannot open the menu and sees `sTweenDisabledMessage` ("Character screen not
available to werewolves.").

### After an entry is chosen

The movie also has `HideMenu` and `ResetStatsButton`. The game calls them when the player chooses an
entry, or presses the direct key of one while the menu is open:

1. The game asks the chosen menu to open. For Skills, the fade to the skills menu starts.
2. For Skills only, it calls `ResetStatsButton`.
3. It calls `HideMenu`.
4. The blur and the wider view are undone, and the movie takes no more input.

For Map, the Tween menu itself is also closed. Closing the menu with Tab or Cancel does not call
`HideMenu`.

## Blur

The world behind the menu is blurred by an image space modifier. The game takes the
"ImageSpaceModifier for inventory menu" default object (`IMID`), which is `ISMTween`
(`000434BB`) in `Skyrim.esm`, and applies it at strength 1.0 when the menu opens. The inventory,
magic, and other menus use the same modifier, so it is counted: it goes away only when the
last menu that uses it closes.

| `ISMTween` value | Time 0 | Time 1 |
| --- | --- | --- |
| Depth of field strength | 1 | 0 |
| Depth of field distance and range | 128, 768 | 128, 768 |
| Radial blur strength | 0.1 | 0 |
| Radial blur ramp up and start | 0.2, 0.2 | 0.2, 0.2 |
| Saturation add | −0.15 | 0 |

Its duration is 1.0 s and its animated flag is off, and every multiply factor is 1. A modifier
that is not animated most likely holds its time-0 values for as long as it is applied, with no
fade ([image space](../rendering/image-space.md)).

## Camera

While the menu is open, the camera widens its view and turns a little toward the
highlighted entry:

- On open, the [field of view number](../camera/field-of-view.md) grows by 10 degrees
  at a fixed 25 degrees a second, so it takes 0.4 seconds.
- A highlighted entry sets a turn target of 0.05 radians (about 2.9 degrees). Each frame the
  turn moves a share of the gap to its target: 4 times the frame time while open, 10 times
  while closing. A share of 1 or more lands on the target.
- On close, the turn and the field of view go back to 0 at the same rates. The move ends
  when the field of view is back, so it can end after the menu has shut.
- The camera does not move closer to the player.
