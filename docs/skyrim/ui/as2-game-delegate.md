---
type: Game Behaviour
title: GameDelegate bridge
description: "How the game movies use Scaleform GameDelegate, and what the tween menu, start menu, inventory menu, and quest journal movies contain."
tags: [engine, swf, actionscript, ui, scaleform]
---

# GameDelegate bridge

`gfx.io.GameDelegate` is Scaleform's channel to the host, and vanilla uses it: 1,520 references
across 38 of the 53 movies.

The delegate is ActionScript shipped inside each movie. In `startmenu.swf`,
`_global.gfx.io.GameDelegate` has `call`, `receiveResponse`, `addCallBack`, `removeCallBack`,
`receiveCall`, `initialize`, `responseHash`, `callBackHash`, and `nextID`.

## Movie to host

`tweenmenu.swf` calls `HighlightMenu(3)`, where 3 is the only argument, so a response ID cannot be
told from an ordinary argument by its shape. The delegate's own bookkeeping decides instead. It
writes `responseHash[id]` just before the call when the movie passed a callback, and passes -1 when
it did not. So an ID is a number that is either -1 or a live `responseHash` key, and only a movie
with a delegate can make either.

## Host to movie

The host calls a callback the movie registered with `addCallBack`, through `receiveCall`. Some
movies put their host entry points on a named instance instead. `hudmenu.swf` has its HUD functions
on `/HUDMovieBaseInstance`.

## What the vanilla movies showed

### tweenmenu.swf

Skyrim's four-way pause selector (Skills, Magic, Inventory, Map). Its options are clips in the
movie, not data from the game. Its class `TweenMenuObj` has `StartOpenMenuAnim`,
`onFinishOpenMenuAnim`, `handleInput`, `onInputRectMouseOver`, `onInputRectClick`,
`StartCloseMenuAnim`, and `onCloseComplete`. Opening it takes `SetPlatform`, `InitExtensions`, and
`StartOpenMenuAnim`. Arrow keys and the pointer each move the selection and call `HighlightMenu(n)`.
Opening calls `OpenAnimFinished()` and closing calls `CloseMenu()`. Every call is handled. The
misses left are the gamepad focus path (`getControllerFocusGroup`, `findFocus`,
`getControllerMaskByFocusGroup`) and one-shot `_global` guard reads (`gfx`, `Shared`, `Components`).

### startmenu.swf

This is Skyrim's title screen, not the in-game system menu. Its 1,674-string pool has no
`$SETTINGS`, and its rows are Continue, New, Load, Creations, Mods, Credits, Quit, and Help. The
in-game system menu is `quest_journal.swf`, whose pool has `$SYSTEM`, `$SETTINGS`, `$CONTROLS`,
`$SAVE`, `$LOAD`, `$QUIT`, and the settings tree ([system menu](system-menu.md)).

`_root.CodeObj` is not a host object, though the bytecode only calls through it. The movie makes it
itself: `StartMenu`'s constructor runs `_root.CodeObj = this.codeObj = new Object()` and installs
`_root.ReleaseCodeObject` and `_root.onCodeObjectInit`. All 16 names reached on it are outbound
calls on the Bethesda.net login path (`initLogin`, `BeginLogin`, `GetBnetUpdate`,
`ModsBlockedByBnet`, `CClubBlockedByPermissions`, `CClubBlockedByBnet`, `startEditText`,
`endEditText`, `onLoginScreenOpen`, `onLoginScreenClose`, `attemptLogin`, `createQuickAccount`,
`AcceptLegalDoc`, `PopulateEULA`, `PlaySound`, `PlayOKSound`). No-op natives answer them, and the
login screen never opens.

The list is filled by three calls in order: `SetPlatform(0, false)` and `InitExtensions` on
`/MenuHolder/Menu_mc`, then the delegate callback `sendMenuProperties` with 14 flat arguments.
`InitExtensions` registers that callback: the movie goes from 4 callbacks to 17. `setupMainMenu`
then clears `MainList.EntriesA`, pushes one `{text, index, disabled, showIcon}` row per enabled
entry, and calls `InvalidateData()`.

The outbound side needs six names: `myLog`, `PlaySound`, `PlayOKSound`, `StartState`, and
`currentState` as delegate functions, and `gfxProcessSound` as a plain `_global` native. `myLog`
alone is called 24 times, all from the movie's own `DoInitAction` blocks. That is why the host can
register functions before bring-up.

### inventorymenu.swf

The movie places three characters it never defines, imported from other movies ([SWF
container](../formats/swf.md)). With the imports it has 373 nodes and 16 classes.
`UpdateItem3D(true)` and `UpdateItem3D(false)` show and hide the turning item. No vanilla movie
calls `EndItem3D`. The movie's `InventoryDefines` names the item card pages, the equip states, and
the quantity limit. It holds no category list.

### quest_journal.swf

`QuestsPage` has 30 methods. `QuestJournalBase` has the `PAGE_QUEST`, `PAGE_STATS`, and
`PAGE_SYSTEM` constants, and the shared list base has `EntriesA`, `entryList`, `iSelectedIndex`,
`InvalidateData`, `ClearList`, and `SetEntry`.

Two details were found by driving it:

- `InvalidateData` rebuilds only as many entry clips as there are rows, and leaves the rest showing
  the previous rows. An emptied list needs `ClearList`, which hides the extra clips.
- An objective row's state is plain `completed` and `failed` booleans. Setting them moves the entry
  clip from its `Normal` frame to `Completed` or `Failed`.
