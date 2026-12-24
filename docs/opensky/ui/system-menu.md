---
type: Subsystem
title: System menu
description: The pause menu - its toolkit-free selector, how it pauses the world through the menu stack, its two settings, and how OpenSky drives the vanilla quest_journal.swf movie.
tags: [engine, ui, menu, swf, settings]
---

# System menu

The movie's contract is on [the Skyrim page](../../skyrim/ui/system-menu.md).

The system menu is the pause menu: Resume, Quicksave, Save, Load, Installed Content, Settings,
Controls, Help, and Quit, the rows of the vanilla System page. It was the first real consumer of
[menu mode](menu-mode.md) input. It can also show itself through the vanilla
`Interface\quest_journal.swf` movie.

The menu works with no install, no renderer, and no movie. Only the movie layer needs them.

## Selector

The selector is a plain value: the rows, the highlighted row, the last result, and the open
page. It knows nothing about the renderer, the movie, or AppKit.

Activating a row returns a result instead of doing the action:

| Row | Result | Who acts |
| --- | --- | --- |
| Resume | resume | The selector closes; the host closes the menu |
| Quicksave | quicksave | The host writes the `Quicksave` slot; the menu stays open |
| Every other row | show page | The page model takes the keys |

Each page is its own model: the Settings page steps the [player settings](../core/settings.md),
the Save and Load pages list saves newest first and ask before an overwrite or a delete, the
Controls page waits for the next key and rebinds it ([control map](controlmap.md)),
Help and Installed Content list topics and show the text of one, and Quit asks Main Menu,
Desktop, or Cancel, with Cancel selected. Main Menu opens the [title menu](main-menu.md).
Cancel on a page returns to the row list.

Up and down wrap around, as the vanilla list does.
Left and right are accepted and ignored, so they count as handled and do not reach the world.
Cancel means Resume, because the vanilla pause menu closes on the key that opened it.

## Pausing the world

Opening the menu pushes `SystemMenu` onto the menu stack, and makes the game view the input
consumer. That push is what pauses the world. The menu does not own the pause. It gets it by being
on the stack.

The control map's Pause key, Esc, opens the menu. While the mouse is captured, the first Esc
releases it instead. Opening it may write a pause autosave. `J` opens the [quest
journal](journal.md).

## Settings

- Game data folder: shown, not changed here. Change it in the Settings window (Cmd+,).
- Master volume: the value in the player settings store, which the audio engine follows.

## The vanilla movie

`startmenu.swf` is still useful for testing the [ActionScript runtime](as2-runtime.md).

Start-up order:

1. Before `start()`, install the handlers the movie calls out to: trace, sound, feature queries,
   and player info.
2. Call `SetPlatform(0)`, `InitExtensions`, `ShowMenu`, and `RestoreSavedSettings(2, false)`. The
   movie then selects its System tab, and the tab opens the page. The journal opens its Quests page
   the same way, with tab 0.

Menu events become Flash key down and key up events. Cancel becomes Tab, not Escape. The movie's
`CloseMenu` call closes the engine menu. If the movie is missing or refuses the input, the engine
selector handles it.

Input must go through the renderer's SWF update batch. That batch rebuilds the draw commands before
it returns. Sending input to the runtime directly changes the movie's selection without redrawing.

The system menu's movie draws on the renderer's menu layer, over the HUD, which stays in
`JournalMode` while the menu is open. The movie is on by default, so play mode shows the menu as
the game does.

No movie problem throws out of a control.

## The movie's own pages

Calls were measured with `openskycli menu system`.

Without game data, the pages keep OpenSky's English words.

The Settings page keeps its values in the [player settings](../core/settings.md). Each page of the
settings catalog lists its rows in the game's order, so a row's place there gives its movie `ID`.
The Survival Mode row gets its `ID` from the running game's globals ([Survival Mode
prompt](../progression/survival-mode.md)). `openskycli menu system` runs no game, so it never shows
that row.

A row that the movie changes calls `OptionChange([ID, value])`, and the engine writes that value
to the store.

OpenSky saves each change as it happens, so it answers `SaveSettings` and `SaveControls` at once.

## The cursor

The pause menu shows the cursor, as in the game. Each click and each move goes to the movie, so
the rows, the sliders, the steppers, the check boxes, and the Controls list take clicks and drags.
Without the movie, a click is the accept button.

## Help and Installed Content

OpenSky answers nothing at once and calls `SetShowMod(true)` once the page has started.

OpenSky writes its own version into the page's version field.

OpenSky always uses the shorter list of installed content ([unverified values](../unverified-values.md)).
