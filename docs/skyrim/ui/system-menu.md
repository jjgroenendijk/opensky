---
type: Game Behaviour
title: System menu
description: The vanilla quest_journal.swf movie behind the pause menu - its rows, start-up order, key handling, calls the game answers, settings and controls pages, quit questions, and the Help and Installed Content lists.
tags: [engine, ui, menu, swf, settings]
---

# System menu

The system menu is the pause menu: Quicksave, Save, Load, Installed Content, Settings,
Controls, Help, and Quit, the rows of the vanilla System page. The vanilla
`Interface\quest_journal.swf` movie draws it.

## The vanilla movie

`startmenu.swf` is the title screen, not the pause menu. Its rows are Continue, New, Load,
Creations, Mods, Credits, Quit, and Help, and it has no `$SETTINGS` string.

The pause menu is `quest_journal.swf`. Its `QuestJournalBase` has three pages: Quests, General
Stats, and System. The [quest journal](journal.md) drives the Quests page with the same
movie and setup, so the two menus cannot be open at once. The System page is `PageArray[2]`, and
the movie builds its own rows:

`$QUICKSAVE`, `$SAVE`, `$LOAD`, `$INSTALLED CONTENT`, `$SETTINGS`, `$CONTROLS`, `$HELP`, `$QUIT`.

Settings opens the movie's own panel with `$Gameplay`, `$Display`, and `$Audio`. Quit shows
`$Main Menu` and `$Desktop`. The game resolves each token through the
[translation map](../formats/translation-strings.md). The pages and transitions are the movie's own.

Start-up order:

1. Before `start()`, install the handlers the movie calls out to: trace, sound, feature queries,
   and player info.
2. Call `SetPlatform(0)`, `InitExtensions`, and `ShowMenu`.
3. Call `RestoreSavedSettings(aiSavedTab, abTabsDisabled)`, a callback of the movie, with the tab to
   open and whether the tabs are disabled. The tab is the one from the last time, or the first.

`RestoreSavedSettings` does the rest. It sets `iCurrentTab`, brings that page to the front, and
selects its tab button. The tab group then calls `onTabChange`, which calls the page's `startPage`.
`startPage` sets the focus and adds the list's `itemPress` listener. Without it, accept on a row
does nothing. With `abTabsDisabled` true the movie disables the `$QUESTS` and `$GENERAL STATS` tabs
and opens `$SYSTEM`. The game sends true when a script has disabled the journal tabs through the
call that disables player controls, and while one of [four menus](#which-rows-can-be-chosen) is open.

The other two pages fade to `hide`. The open page stops at its `forceFade` label.

### Which rows can be chosen

The movie asks for the state of six rows with `SetSaveDisabled`. It does so once each time the
journal opens, at the first show of the System page. Going back to the page does not ask again. The
movie also asks when the game calls its `RefreshSystemButtons`. The game does that after an autosave
is written, after a save file is deleted, and at an event of a remote gamepad.

- Quicksave and Save are disabled together while the game cannot save. Any of these is enough:
  - the player is dying or dead;
  - `Game.SetInChargen` disabled saving;
  - VATS is active;
  - the player gets on or off a mount, or takes part in a paired animation such as a kill move;
  - the camera is in the furniture state, also when that state waits below another one
    ([furniture camera](../camera/vehicle-camera.md#on-a-chair-or-a-bed)), in the animated state, or
    changes between first and third person;
  - an open menu does not allow saving.
- Load is disabled when the list of saves is empty, while an open menu forbids loading, and while
  the player is in a vehicle. Only `SetVehicle` puts the player in one, as in the opening cart. A
  horse, a dragon, and `SetVehicle` with an actor as the vehicle do not count.
- Installed Content, Settings, and Quit are disabled together at the first show while the save system
  still works on a save or a load. A refresh always enables them. In the PC game no such work was
  found, so the three rows are always enabled there.
- Controls and Help are never disabled; the movie enables them.

A running save or load does not disable Quicksave or Save. The game checks the same conditions again
when a save really starts. If one fails, the player sees `sCantSaveNow`; an autosave fails without a
word. The quicksave and quickload keys use the same conditions as the rows. When one fails, the key
does nothing.

These menus forbid something while they are open. Every other menu, such as the Sleep/Wait Menu, the
Loading Menu, the console, and the HUD, allows both.

| Menu | Save | Load |
| --- | --- | --- |
| Dialogue Menu, InventoryMenu, ContainerMenu, BarterMenu, magic menu, Crafting Menu | No | No |
| StatsMenu, LevelUp Menu, Lockpicking Menu, Book Menu, GiftMenu | No | No |
| MessageBoxMenu, FavoritesMenu, MapMenu, RaceSex Menu, Training Menu, Tutorial Menu | No | Yes |
| TweenMenu, Mist Menu | Yes | No |

The Dialogue Menu, the Crafting Menu, the TweenMenu, and the Mist Menu have one more effect: while one
is open, the journal opens with its tabs disabled.

### Input

Menu events are Flash key down and key up events. `SystemPage.handleInput` goes back a page on
`NavigationCode.TAB` and ignores `ESCAPE`, as the vanilla inventory menus do. The movie's own
Settings row opens `SystemPage.SETTINGS_CATEGORY_STATE` through `StartState(aiState)`. The movie's
`CloseMenu` call closes the menu.

## The movie's own pages

With the movie up, the Save, Load, Controls, and Quit pages are the movie's own. Each row press
calls the game, and the game answers with data. Calls read from the movie's `SystemPage` class:

| Movie calls | Game answer |
| --- | --- |
| `SAVE` or `LOAD` with the list and a batch size | Fills the `SaveLoadPanel` list, newest first, then `onSaveLoadBatchComplete`. Saving adds a `[NEW SAVE]` row at the top |
| `SaveGame`, `LoadGame`, `DeleteSave` with a row | Writes, loads, or deletes that save. When saving, row 0 is a new save |
| `PrepSaveGameScreenshot` with a row | Puts the save's `THMB` picture in the movie's image slot, then `ScreenshotReady`. While saving, the movie sends the row minus 1, so the New Save row is -1: it shows a picture of the frame drawn now, the picture a new save would get |
| `RequestInputMappings` with the list | One entry per remappable gameplay event: its text, its key art, the key code, and a sort index |
| `StartRemapMode` with an event | The game waits for the next key, rebinds it, and calls `FinishRemapMode(true)`; a reserved key gives `false` |
| `ResetControlsToDefaults` | Restores the default bindings and fills the list again |
| `QuitToMainMenu`, `QuitToDesktop` | Opens the title menu, or quits |

A mapping entry's key art is the key's name in `interface\controls\pc\keyboard_english.txt`, such as
`L-Ctrl` or `Mouse1` ([control map](../formats/controlmap.md), "Key names"). The movie draws the
button with that name. The X key deletes a save and T lists the characters, as in the movie's own
key handler.

The save and load pages, their questions, and the progress line read string settings:
`sMenuDisplayNewSave` names the new-save row, `sSaveOverSaveGame` and `sDeleteSaveGame` ask before
overwriting or deleting, and `sQuickSaving`, `sSaveSuccessful`, `sLoading`, `sDeleteSuccessful`, and
`sSaveFailed` fill the progress line. A save's title is its slot and the character's name, or
`sDefaultPlayerName` when it has none. An autosave slot reads `sAutosaveAbbrev` and its number, and
the quicksave slot `sQuicksaveAbbrev`. The detail line follows the game's save description:
`<sLevelAbbrev> <level>: <location>, <sPlayTime>: <time>`. The location uses `sDefaultCellName`
for an exterior cell and `sMenuDisplayUnknownLocationString` when there is no cell.

The Settings page keeps its values in the player settings. The movie runs
the page: its category list, its option lists, the keys, and the cursor. A category builds its own
rows, each with `text`, `movieType`, and stepper `options`, and passes the array in
`RequestGameplayOptions`, `RequestDisplayOptions`, or `RequestAudioOptions`. During that call the
game gives each row it knows a `value`, an `ID`, and a `defaultVal`. The same script then
removes every row without an `ID`, so a row the game does not support, such as
`$Use Kinect Commands`, disappears. For Audio the game also adds one slider per sound category
after `$Master`. The movie then draws the list and starts `OPTIONS_LISTS_STATE` itself.

The game gives each row its `ID` by the row's place in the array, from fixed tables. The IDs
are unique across the three pages, because one `OptionChange` handler serves them all:

| Page | Places | IDs |
| --- | --- | --- |
| Gameplay | 0 to 11 | 0 to 11. Place 5, Survival Mode, gets its ID only while the global `Survival_ModeCanBeEnabled` (default object `SRVS`) equals 1. Place 12, `$Use Kinect Commands`, gets none. |
| Display | 0 to 5 | 13 to 18 |
| Display | 6 to 9 | None, so the movie removes these rows |
| Display | 10 to 13 | 23 to 26 |
| Audio | 0, `$Master` | 27 |
| Audio | each later row | The `SNCT` FormID of its sound category, one row per category with the menu flag |

So IDs 12 and 19 to 22 are never sent. The rows, in the order of their places:

- Gameplay: Invert Y, Look Sensitivity, Vibration, 360 Controller, the missing Creations check on
  loading a save, Survival Mode, Difficulty, Show Floating Markers, Save on Rest, Save on Wait, Save
  on Travel, Save on Pause, Use Kinect Commands.
- Display: Brightness, HUD Opacity, Actor Fade, Item Fade, Object Fade, Grass Fade, then the Shadow,
  Light, Specularity, and Tree LOD fades, then Crosshair, Dialogue Subtitles, General Subtitles, and
  the depth of field intensity.

The Shadow, Light, Specularity, and Tree LOD fade options do nothing: the game neither fills their
rows nor acts on a change. The Actor, Item, and Object Fade options also move the [highlight
fade](../rendering/object-fade.md#highlight-and-reflection).

The Survival Mode row is on when the global `Survival_ModeToggle` (default object `SRVT`) is
exactly 1. With any other value, or no such global, it is off. A change by the player writes 0 or 1
to that global, and the default is off. The menu neither reads nor writes `Survival_ModeEnabled`
(`SRVE`); the scripts of Survival Mode do.

The sound category rows follow the order in which the game loaded the `SNCT` records: their order
inside the file, plugin after plugin. It is not the FormID order. A record that overrides an older one
keeps the older one's place. The vanilla rows after `$Master` are:

| Row | Record | FormID | Default |
| --- | --- | --- | --- |
| 1 | `AudioCategorySFX` | `0172A1` | 1.0 |
| 2 | `AudioCategoryFST` | `0F5FFC` | 0.8 |
| 3 | `AudioCategoryVOCGeneral` | `0876BD` | 0.8 |
| 4 | `AudioCategoryMUS` | `071E64` | 0.5 |

Each row's text is the category's `FULL`, its value the player's stored volume, and its default the
record's `UNAM`. The game stores the player's volume for up to 8 categories. A category with no stored
volume, or with no free place, starts at its default.

The movie rewrites a row clip it reuses from another page only when the clip's `ID` changes.

A row that the movie changes calls `OptionChange([ID, value])`. An arrow key, a click on a stepper
arrow, a slider, or a check box does this. So does the movie's `$Defaults` button, which sets each
row to its `defaultVal`.

### Settings rows and saving

The movie fixes each page's rows and their kind: 0 is a slider, 1 a stepper, and 2 a check
box. The Gameplay page, for example, has a Save on Pause stepper, a
Difficulty stepper, and a Look Sensitivity slider. Difficulty value 0 is Very Easy, 2 is Normal, and
5 is Legendary. Save on Pause values 0 to 6 are 5, 10, 15, 30, 45, and 60 minutes, and Disabled.
Under the cursor the row finds the part on top:

- Slider: the thumb, the two arrows, and the track react to press and release.
- Stepper: the two arrows react to press and release. A click on the value acts as the next
  arrow.
- Check box: toggles on release.

Each change calls `OptionChange(ID, value)` and plays `UIMenuPrevNext`. A slider's value is its
scroll position divided by 20, so 0 to 1. A stepper's value is the chosen index, and a check
box's is 0 or 1. When the player leaves a changed page, the movie shows `$Saving...` and,
1000 ms later, calls `SaveSettings`, or `SaveControls` for the Controls page. It then ignores
every key until the game calls `onSettingsSaved` on the System page.

### Controls rows and remapping

The movie asks for the rows with `RequestInputMappings` and the chosen category, then sorts them
by each row's sort index. Only the Switch titles are fixed in the movie. While it waits, the
list takes no selection. A failure shows `$That button is reserved.`

The sort and the draw, `MappingList.InvalidateData`, run in the same script as the request,
and the movie asks only while its list is empty. So the game fills the list during the call.
An answer after the call would land in a list the movie has already drawn empty. `MappingList`
is the `List_mc` clip inside `InputMappingPanel`; the panel itself has no `InvalidateData`.
After a reset the game redraws `InputMappingPanel/List_mc` itself.

```mermaid
stateDiagram-v2
    [*] --> List
    List --> Waiting: row pressed / show "Press a button to map to this action."
    Waiting --> Remapping: 200 ms passed / StartRemapMode
    Remapping --> Reserved: game answers false
    Reserved --> List: 1000 ms passed
    Remapping --> List: game answers true / sort rows, mark changed
    List --> Saving: leave a changed page / show "Saving..."
    Saving --> [*]: 1000 ms passed / SaveControls
```

The list is a `Shared.BSScrollingList`, and the game never scrolls it: the game fills it and
leaves the rest to the movie. On PC with no gamepad, the platform is 0. There an Up or Down key moves
the selection and its highlight, but the list scrolls only on a mouse wheel notch. So moving past the
last row on screen with the keys selects a row that stays out of view, as in the game. With a gamepad
active the platform is 1, and the same key scrolls the list to keep the selection in view
([keys the game sends](as2-input.md#keys-the-game-sends)).

The game keeps changed bindings in a custom control map file beside the default
`Interface/Controls/PC/ControlMap.txt`, so they last after a restart.

### Quit

```mermaid
flowchart TD
    A[Quit page] --> B{"Computer?"}
    B -- yes --> C["List: Main Menu (0), Desktop (1)<br/>selection starts on Main Menu"]
    B -- no --> D[Main menu question at once]
    C -- Main Menu --> D
    C -- Desktop --> E[Desktop question]
    D -- yes --> F[Title menu]
    E -- yes --> G[Quit the game]
```

Both questions show inside the movie: `$Quit to main menu?  Any unsaved progress will be
lost.` and `$Quit to desktop?  Any unsaved progress will be lost.`

## Help and Installed Content

The movie builds both rows itself. `SystemPage.onCategoryButtonPress` maps a row to a case of
its switch, so the row index is not the case number. The base asks `ShouldShowMod` in
`InitExtensions` and names `SetShowMod` as the callback. `SetShowMod(true)` adds the
`$CREATIONS` row at `MOD_MANAGER_BUTTON_INDEX` (4), but only to a list that already has rows.
`SystemPage.onLoad` fills the list after `InitExtensions` runs, so the game's later answer finds
the rows. Without that row, every row from 4 on
moves up one case. `$INSTALLED CONTENT` is row 3 and `$HELP` is row 7. Pressing `$CREATIONS`
calls `ModManager`, which opens the online Creations store in the game.

The System page's `startPage` calls `SetVersionText([VersionText])`. The game writes its
version into that field, which sits in the page's corner.

| Row | Movie calls | Then |
| --- | --- | --- |
| Installed Content | `PopulateCreationClubTopics([entryList])` | Sorts the list, then `CREATIONS_LIST_STATE` (11) if it has rows |
| Help | `PopulateHelpTopics([entryList])` | Sorts the list, then `HELP_LIST_STATE` (13) if it has rows |
| A topic | `RequestCreationClubText` or `RequestHelpText([entry.index, titleField, textField])` | `CREATIONS_TEXT_STATE` (12) or `HELP_TEXT_STATE` (14) |

The movie checks the list length right after the populate call, so the game fills the list
inside the call, not after the event as it does for the save calls. Each entry has `text` and
`index`; the movie hands `index` back when a topic is pressed. The game writes the title and
the text into the two fields it passes. The text field is a component, so the game writes
its `textField`. The movie then turns each `[Event]` tag into key art: its `CreateButtonArt` calls
`GetButtonFromUserEvent` with the controlmap user event, and the game answers with the bound
key's name. Without that answer the movie faults before it shows the text.

The movie then calls `flash.display.BitmapData.loadBitmap` with that name and `.png`, such as
`E.png`. The movie exports one bitmap per key under that name. When the bitmap has a size, the
movie writes `<img src='E.png' height='h' width='w'>` into the `htmlText`, and the field draws
the picture in the line of text. With a gamepad connected, the answer is the gamepad art name,
such as `360_A`. An event the player cannot remap, such as a camera event, answers with its
first input in `controlmap.txt`.

Help lists the `HelpManualPC` form list, which the `HMPC` default object names
([UESP DOBJ](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/DOBJ)). Each entry is a
`MESG`: its `FULL` is the title and its `DESC` the text.
DLC and Creation scripts add their own topics to the list with `AddForm`, such as the quest
script `DefaultAddMessageToHelpMenuScript` and the fishing Creation's `AddHelpArticles`. The page
lists the plugin entries, then the forms scripts added.

Installed Content works the same way with the `HelpManualInstalledContent` form list in
`Update.esm`, which the `HMCC` default object names. It holds seven messages, such as
`Help_ccBGSSSE001` ("Fishing") and `Help_ccQDRSSE001` ("Survival Mode"). The game shows every
entry, whether or not its plugin is installed, and a plugin with no entry does not appear. In
the text, each carriage return shows as a space. A mod changes the list only by overriding the
form list or its messages.

A second list, `HelpManualInstalledContentAE` (77 messages, `HMAE`), is used when a check in
the game passes, likely that the player owns the Anniversary Edition upgrade.

The game fills the list from one of these two default objects, and it reads no other file for
it. The Creations download
menu keeps a separate `ContentCatalog.txt`, which this list does not use. The default object
tags were read from `Update.esm` on the install.
