---
type: Subsystem
title: Title menu and new game
description: How OpenSky draws the title menu, holds the world, starts a new game, starts at a chosen
  place, answers the load list, and plays the credits.
tags: [engine, ui, menu, save]
---

# Title menu and new game

The game's title menu, movie, and timing are on [the Skyrim page](../../skyrim/ui/main-menu.md).

The launcher's Play button opens the game on this menu, as the original game does. Developer mode
opens in the world. The launcher's "Play the startup logo" setting turns the logo movie off.

## The vanilla movie

The movie facts were measured with `openskycli swf movie-probe` and `swf action-list`.

- OpenSky sends `OpenSky.<iUpdateESMVersion>`, `OpenSky.8` with the install, as the version text. It
  sends `false` for the flags that show the DLC, Creations, Mods, Help, and console rows.
- On `NEW`, OpenSky calls `ConfirmNewGame` with `sConfirmNew`, and starts the game when the movie
  calls `StartNewGame` after a yes. When a game is in progress, OpenSky calls `ConfirmContinue` with
  `sConfirmContinue`, and loads the newest save when the movie calls `ContinueLastSavedGame` after a
  yes. Otherwise Continue loads at once.
- When the player's settings file cannot be read, an OK box over the main menu says so, once, with
  `sCantLoadSettings`. When only its controls cannot be read, it says `sCantLoadControls`. The
  defaults are used in both cases.

## The backdrop

OpenSky draws the scene through the loading screen's cover layer, so the world is hidden.

- The cover's particle systems run on wall time, because the menu pauses the world.

## The held world

No world loads while the title menu is open. The player can pick a save in another
world, so a world loaded beforehand could be the wrong one. Opening the title menu holds
the cell streamer; the first move of the player releases it. That move is the opening
quest's `MoveTo` for New, the save's place for Load and Continue, or a launcher start. A
start picked before any cell loaded recentres the streamer on the move, so the launch cell
`Tamriel (6,-2)` never loads first.

## New game

A new game:

1. Clears the world state, the script instances, and the timers.
2. Sets the clock to the vanilla start time ([game clock](../world/game-clock.md)).
3. Starts the quests the load order's `.seq` files list ([story
   manager](../quests/story-manager.md)).
4. Starts `MQ101`, the opening quest, by its editor ID.
5. Runs the quest's start-up stage.

The screen stays covered from the choice of New until the player stands at the marker, and
the player is then put back into walk mode. Until the quest's `MoveTo`, the cover is a dark
screen and not the loading menu, because the loading menu pauses the scripts that make the
move. If no move comes within 30 seconds of simulation time and 900 frames, the cover lifts and the
world loads where the player stands. Scripts advance by the frame, so a slow device needs the frame
count.

`ShowTitleSequenceMenu` loads the movie on the renderer's overlay layer, because the HUD holds the
main layer. `StartTitleSequence` plays the clip it names, matched without case, and
`HideTitleSequenceMenu` removes the movie. A clip asked for while the movie still loads plays once
it is up. The movie moves on by a smoothed frame clock of its own, capped as the world's is, so
the titles last longer on a machine that cannot keep up. A book or level-up menu that opens
meanwhile takes the overlay layer, and the titles do not come back. The movie's contract was read
with `openskycli swf action-list --movie titles.swf` and checked with `openskycli swf
movie-probe`. `openskycli game debug titles show`, then `debug titles Sequence1`, drives the same
hooks, and `state menu` shows `titles`.

The `MQ101` aliases that name unique actors fill from the location records ([quest
state](../quests/state.md), "What does not fill yet").

OpenSky plays the opening cart ride. The player sits in a cart, in cart mode. The horses pull the
carts with their riders from the start, through the Helgen gate, and into Helgen.

OpenSky plays the opening cart ride. The player sits in a cart, in cart mode.

`debug quest MQ101 75` in the [agent control](../tools/agent-control.md) runs the stage that opens
the race menu.

`MoveTo` on the player stores the place of the target with the offset, and the next frame makes the
move ([rules](../../skyrim/scripting/papyrus-moveto.md#the-player)). The place comes from the
loaded cells or from the plugins' placements, and the cell of the target loads before the player
is placed. A short move keeps the loaded cells and places the player at once.

`MoveTo` on any other reference writes the position of the target plus the offsets as a transform
change. When the target stands in another cell, the reference also gets that cell.

The `MQ101` fragment calls were read with the PEX disassembler into
`.logs/probe-mq101/functions.txt`.

OpenSky gives the smoothed time to the world, the game-hour clock, the camera clock (the player and
the dynamic bodies, such as a cart), and the animation clock. If one of them took the raw time, a
cart would move a little out of step with its horse each frame. Audio, weather, and screen effects
keep the raw time.

## New game at a chosen place

The launcher's Play, and `debug newgame` in the [agent control](../tools/agent-control.md), start
a new game at a place instead of the opening. The place is a named interior, a map marker, a
cell by editor ID, or a grid cell. The launcher offers only the settlements: the map markers
whose type is City, Town, Settlement, Orc Stronghold, a hold capital (such as Whiterun
Capitol), Raven Rock, or Tel Mithryn. A hold capital's marker sits in its city worldspace, so
the menu groups each place under the top parent (`WNAM`) of its worldspace, such as Skyrim.
The marker type names are xEdit's. `openskycli places` lists the same settlements,
and `--all` lists every named interior and map marker of the active plugins.

Steps 1 to 3 of a new game run, and `MQ101` does not start. The player then moves to the place
behind the loading screen:

- An interior is entered as the console's `coc` enters it.
- A map marker puts the player at the marker's position, as a fast travel does.

On arrival the chosen weather is forced, the chosen item preset is added and worn, and the race
menu opens unless it was turned off. The chosen hour is set before the move. The launcher sets
only the story and the item preset, so the game keeps its own hour and weather and the race
menu always opens; the other options are for `debug newgame`. A start that names
a map marker the load order lacks is refused before anything changes.

The item presets are OpenSky's own choice of `Skyrim.esm` items, not a rule of the game. Each
editor ID was checked with `openskycli record show`.

### The opening, done

The story choice "Helgen done" leaves the world as it is after the opening, without playing it. It
follows the game's own data.

OpenSky starts `MQ101` without its start-up stage, so the player is not moved, and then sets
the same stages and stops it: stage 1 of `MQ102A` or `MQ102B`, then 25, 26, and 1000 of
`MQ101`, then the stop. The launcher's story choice gives the answer of the message box.

A place start keeps the player record's test kit, and a starting items set is added on top of it.

The entries and the fragment were read with `openskycli record show MQ101` and
`openskycli pex QF_MQ101_0003372B --function Fragment_27`.

## Load list

The calls were read with the action disassembler.

| Movie calls | OpenSky answers |
| --- | --- |
| `PopulateCharacterList` | Fills the list with `text`, `id`, `flags`, then calls `onFillCharacterListComplete(true)` |
| `CharacterSelected` | Fills the list with the saves, then calls `onSaveLoadBatchComplete(true, n, n)` |
| `PrepSaveGameScreenshot` | Paints the save's picture, then calls `ScreenshotReady` |
| `IsOKtoLoad` | Calls `ConfirmOKToLoad` |
| `LoadGame` | Loads the save |
| `DeleteSave` | Deletes the save, reads the list again, then calls `OnDeleteSaveUISanityCheck` |

- Characters are sorted by their newest save. A save with no readable name is under
  `Unknown`.
- The save thumbnail is scaled to the picture by nearest pixel. A save without one shows grey.
- The menu opens after the save list is read.
- The Ready Weapon key and the gamepad's X button send X to the movie, as in the System menu. An
  imported Skyrim save is never deleted.
- The movie advances once per frame at its own frame rate, at most 4 movie frames per
  frame. A CLIK row press and a state change need these frames.
- OpenSky selects row 0 after a fill, so Accept works at once.
- The answers run after the movie event that asked, on the main actor. A list the movie
  passed is read back from the runtime's last arguments of that call.

## Save list

Each save carries a `SUMM` chunk with the character name, level, race, location, and play
time, and a `THMB` chunk with a 192 by 108 picture of the frame
([save container](../formats/save.md)). The list reads only these chunks and skips
the rest by length, so a large save lists fast. Play time is real time, carried from the
save that was loaded.

## Credits

The functions the engine adds for the credits movie:

| Function | What OpenSky does |
| --- | --- |
| `requestCredits(field)` | Writes the text of `Interface\credits.txt` into `field`, without HTML tags |
| `getScrollSpeed()` | Returns `fCreditsScrollSpeed` |
| `closeMenu()` | Gives the layer back to the title movie |

The facts were measured with `openskycli swf movie-probe`.
