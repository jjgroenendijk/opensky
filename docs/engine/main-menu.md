---
type: Subsystem
title: Title menu and new game
description: The title menu, what a new game resets and starts, and the save list it loads
  from.
tags: [engine, ui, menu, save]
---

# Title menu and new game

The title menu shows Continue, New, Load, and Quit. Continue shows only
when a save exists and loads the newest one. Quit to Main Menu in the System menu returns
here. The launcher's Play button opens the game on this menu, as the original game does.
Developer mode opens in the world. Before the menu opens, the game plays the Bethesda logo
movie, `BGS_Logo.bik` ([movies](movies.md)). The launcher's "Play the startup logo"
setting turns it off.

## The vanilla movie

The menu draws `interface\startmenu.swf`, the game's own main menu. These facts were measured on the
install with `openskycli swf movie-probe` and `swf action-list`:

- The menu clip is `/MenuHolder/Menu_mc`, with class `StartMenuObj`. Its row list is
  `MainListHolder/List_mc`. The list reacts to keys only while it has focus.
- Each row clip (`Entry0` and up) has its own `onRollOver`, which selects the row, and
  `onPress`, which picks it. So the cursor goes to the movie as a stage point, and the
  movie's hit test finds the row ([AS2 input](as2-input.md)). The rows sit at the
  right edge of the 1280 x 720 stage.
- The engine fills the rows by calling the `sendMenuProperties` callback with 14 values.
  Flag 0 shows Quit. Flag 1 shows Continue and enables Load. Value 2 is the version text.
  OpenSky sends `OpenSky.<iUpdateESMVersion>`, `OpenSky.8` with the install, because the
  game ends its own version with that setting.
  Flag 3 starts on the Press Start screen. Flag 9 skips the Bethesda.net login screen.
  The other flags show the DLC, Creations, Mods, Help, and console rows; OpenSky sends
  `false` for all of them.
- A chosen row calls the engine through `GameDelegate.call`: `CONTINUE`, `NEW`,
  `PopulateCharacterList` for Load, and `OpenCreditsMenu` for Credits. Quit first shows the
  movie's own confirm question, then calls `QuitToDesktop`.

Differences from the game:

- Delete in the Load list does nothing. Saves are deleted in the System menu.
- The movie has `ConfirmNewGame` and `ConfirmContinue` callbacks, so the game can ask a
  question before New and Continue. On `NEW`, OpenSky calls `ConfirmNewGame` with
  `sConfirmNew`, and starts the game when the movie calls `StartNewGame` after a yes. The
  game uses `sConfirmNewMods` when Creations are loaded; OpenSky has no Creations manager.
  The game asks before Continue only while a game is in progress: after a new game or a load
  in this run, the player quit to the main menu. Then OpenSky calls `ConfirmContinue` with
  `sConfirmContinue`, and loads the newest save when the movie calls `ContinueLastSavedGame`
  after a yes. Otherwise Continue loads at once. Both questions show in the movie's own
  question panel, not in a message box: `sConfirmNew` is "Start a new game?" and
  `sConfirmContinue` is "Continue from your last saved game?". The pause menu's Quit list
  reaches this menu ([system menu](system-menu.md#quit)).
- When the player's settings file cannot be read, an OK box over the main menu says so, once,
  with `sCantLoadSettings`. When only its controls cannot be read, it says `sCantLoadControls`.
  The defaults are used in both cases.

## The backdrop

Behind the movie, the game draws the 3D logo `meshes\interface\logo\logo.nif` and the
smoke `meshes\interface\intmenufogparticles.nif` on black. It does not use a cell: it
builds the same small scene as a loading screen, with its own camera and lights
([loading screens](loading-screens.md#the-games-scene)). OpenSky draws it through
the loading screen's cover layer, so the world is hidden.

| Part | Value |
| --- | --- |
| Camera | At (-50, 600, 80), looking at (-50, 0, 0), with +Z up |
| Field of view | The loading screen's 75, about 17 degrees wide |
| Logo | At the origin, turned 180 degrees about Z, scale 1; on a screen wider than 16:9 its scale shrinks by (16/9) / aspect |
| Smoke | At the origin, turned -180 degrees about Z |
| Light | The loading screen's three point lights; a black ambient light from every side |
| Image space | The `LSIS` default object, `LoadScreenIS` ([loading screens](loading-screens.md#image-space)) |

The logo has no inventory marker, so the 180-degree turn is all its rotation. Its bounds
run from 4 to 43 on X, so after the turn it sits 26 units to the camera's left. In a
reference game capture the logo stands about 14% of the screen width left of the centre
and fills about 70% of the screen height, which this scene gives.

The smoke volume is about 850 units wide, while the camera sees about 180 units across at
the logo. So only a small part of the smoke shows, mostly at the edges.

- The smoke's controllers start at 0 when the menu opens. There is no warm-up.
- The smoke model's emitter mesh is not drawn: all of its 538 vertices have alpha 0, and
  its shader sets `Vertex_Alpha`, so the palette lookup gives alpha 0. Only the particles
  show.
- The cover's particle systems run on wall time, because the menu pauses the world.
- When the menu closes, the game sends the smoke the `StopEffect` event, so it can fade
  out. OpenSky removes the smoke at once.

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
2. Sets the clock to the vanilla start time ([game clock](game-clock.md)).
3. Starts the quests the load order's `.seq` files list
   ([story manager](story-manager.md)).
4. Starts `MQ101`, the opening quest, by its editor ID. Its record is not flagged to start
   with the game, and no `.seq` file or default object names it. [WARNING] How the game
   starts it is not confirmed; this is an observation of `Skyrim.esm`.
5. Runs the quest's start-up stage. Its fragment moves the player to the reference in its
   `PlayerStartMarker` alias, on the cart near Helgen, with `ObjectReference.MoveTo`. The
   fragment reads each alias with `GetRef` ([quests](papyrus-quests.md)).

The screen stays covered from the choice of New until the player stands at the marker, and
the player is then put back into walk mode. Until the quest's `MoveTo`, the cover is a dark
screen and not the loading menu, because the loading menu pauses the scripts that make the
move. If no move comes within 30 seconds of simulation time, the cover lifts and the world loads
where the player stands.

The same fragment then calls `Game.FadeOutGame` and `Game.ShowTitleSequenceMenu`, and
`MQ101QuestScript` plays `Sequence1` to `Sequence4` with `Game.StartTitleSequence` before
`Game.HideTitleSequenceMenu`. The CK wiki says a sequence is "a given animation in the title
menu". `interface\titles.swf` draws these titles over the cart ride. Its first frame stops the
clips `sequence1` to `sequence4` on their own first frame, and the movie has no background, so
the world stays visible. `ShowTitleSequenceMenu` loads the movie on the renderer's overlay layer,
because the HUD holds the main layer. `StartTitleSequence` plays the clip it names, matched
without case, and `HideTitleSequenceMenu` removes the movie. A clip asked for while the movie
still loads plays once it is up. A book or level-up menu that opens meanwhile takes the overlay
layer, and the titles do not come back. The movie's contract was read with
`openskycli swf action-list --movie titles.swf` and checked with `openskycli swf movie-probe`.
`openskycli game debug titles show`, then `debug titles Sequence1`, drives the same hooks, and
`state menu` shows `titles`.

### Title timing

The start-up fragment waits 0.1 s, then calls `FadeOutGame(false, true, 14.0, 15.0)`. This fades in
from black: 14 s of black, then 15 s to full view. It then opens the titles and waits 4 s. The quest
script's timer then starts `Sequence1`, waits 5 s, starts `Sequence2`, waits 12 s, starts
`Sequence3`, waits 5 s, starts `Sequence4`, waits 10 s, and closes the titles. The movie runs at 30
frames a second, and each clip's own length ends its title; the timer only starts the next one.

The `Fader Menu` is open for all 29 s of this fade. The keys that open menus and the hotkeys are
dropped for that time ([camera on a vehicle](vehicle-camera.md#looking-around-while-seated)).

The gaps between the titles are `RegisterForSingleUpdate` calls of `MQ101QuestScript`, not
`Utility.Wait` calls.

The script waits count real time. `Utility.Wait` turns its seconds into whole milliseconds, cut
toward zero, at most 86,400,000 ms (86,400 s). Each script update adds the time of the real-time
millisecond clock since the last one, at most 166 ms, and adds nothing while a pausing menu is open
or the scripts are frozen. The time multiplier is not applied. With smoothing on, that clock adds
the smoothed frame time x 1,000, cut to whole milliseconds, each frame. At 60 frames a second it
adds 16 ms a frame, so it runs about 4% slow; with smoothing off it equals the raw counter. A clock
that runs backwards adds 0. A wait of 0 or less returns at once and waits for nothing.
`Utility.WaitMenuMode` uses a second counter that gets the same time, also in menus, but not while
the scripts are frozen.

`Utility.WaitGameTime(hours)` counts thousandths of a game day, about 4.3 real seconds at
timescale 20. Its end is (game days passed + hours / 24) x 1,000, cut toward zero, with no lower
limit of one. Each script update sets the counter to (game days passed) x 1,000, cut toward zero.
A wait of 0 or fewer hours returns at once.

Example: `WaitGameTime(1)` on day 3.0004 ends at trunc(3,042.07) = 3,042, so at day 3.042.

So a title card's timer and the cart ride both stop in pausing menus, but drift apart when a frame
takes longer than 1/6 s, when the time multiplier is not 1, through the 166 ms cap, or through the
script clock's lost fractions of a millisecond ([the frame time](#the-frame-time)).

The titles and the fade have their own clocks:

- The title menu's movie moves on by the interface's own smoothed frame time, without the time
  multiplier, at the movie's 30 frames a second. Each frame the movie also gets `CurrentTime`,
  the interface's millisecond counter.
- A script fade (`Game.FadeOutGame`) moves on by the main smoothed frame time, without the
  multiplier. It carries fade in or out, black or white, the seconds before it starts, and its
  length. It does not pause the game.
- Both keep running while a pausing menu is open.
- The title menu has no menu flags: it pauses nothing, slows nothing, and takes no input. The
  world and the cart ride go on at full speed under it.
- An image space modifier ages by the smoothed frame time times the time multiplier, and only
  on frames with no pausing menu open while the game is not frozen.

| Clip | Frames | Fade in | Fade out starts | Gone after |
| --- | --- | --- | --- | --- |
| `Sequence1`, `Sequence2` | 135 | frames 0 to 37 | frame 89 | 4.5 s |
| `Sequence3` | 166 | not read | frame 111 | 5.5 s |
| `Sequence4` | 166 | not read | frame 120 | 5.5 s |

In seconds from the moment the titles open:

```mermaid
gantt
    dateFormat x
    axisFormat %S
    section Script timer
    Titles open, wait 4 s   :0, 4000
    Wait 5 s                :4000, 9000
    Wait 12 s               :9000, 21000
    Wait 5 s                :21000, 26000
    Wait 10 s               :26000, 36000
    section On screen
    Sequence1               :4000, 8500
    Sequence2               :9000, 13500
    Sequence3               :21000, 26500
    Sequence4               :26000, 31500
```

A fade in raises the alpha from 0 to 1 while a 23-pixel blur shrinks to 0. A fade out lowers
the alpha to 0 while the blur grows back to 23 pixels. The clip then stops on an invisible
frame. In the reference game "Presents" was gone about 5 s after it started. OpenSky steps the
movie at its own 30 frames a second from the wall clock, not once per drawn frame, so a title
lasts as long on a slow machine. The quest script's waits count the capped real-time clock, so
the gaps between the titles grow only through the 166 ms cap and the lost fractions of a
millisecond. The titles end at a fixed place on the cart's road
([cart ride](opening-cart-ride.md#titles-and-the-road)).

The `MQ101` aliases that name unique actors fill from the location records ([quest
state](quest-state.md), "What does not fill yet").

OpenSky plays the opening cart ride. The player sits in a cart, in cart mode. The horses pull the
carts with their riders from the start, through the Helgen gate, and into Helgen.

The cart horses stand until stage 15. Each horse alias (`CartHorse1`, `CartHorse2`) lists its
packages in this order: `MQ101StayAtCurrentLocationExterior` (stage 60 or more), Patrol5 to
Patrol1, then `DefaultStayAtCurrentLocationSkipFallout` with no conditions. Before stage 15 no
patrol passes, so the last package holds the horse in place. The start-up stage enables the
horse, moves everyone, fades in, and opens the titles; it sets no stage. Stage 10, with
`GameHour` 7, is set by another fragment. Stage 12 is set when all the starting cells have loaded,
and stage 15 follows 2 s after it ([cart ride](opening-cart-ride.md#packages-by-stage)).

| Package | Stages | Preferred speed |
| --- | --- | --- |
| `MQ101CartHorse1Patrol1` | 15 to 19 | 3, fast walk, 173.84 units a second |
| Patrol2 | 20 and more | 0, walk |
| Patrol3 | 22 and more | 0, walk |
| Patrol4 | 30 and more | 0, walk |
| Patrol5 | 37 to 59 | 0, walk |

The patrols use the `PatrolStaticPathing` template. Patrol1's flags are `0x00103008`: maintain
speed at goal, use preferred speed, `0x1000`, and ignore combat. The horse race is
`CartHorseRace`. Its movement type `Horse_Default_MT` walks at 125.11 and runs at 450. The race menu
then opens where `MQ101` calls `Game.ShowRaceMenu` ([race menu](race-menu.md)), in Helgen
after the cart scene, as in the game. `debug quest MQ101 75` in the [agent
control](../tools/agent-control.md) runs the stage that opens the race menu.

`MoveTo` on the player ignores the offset and rotation arguments. A target outside the loaded cells
is looked up in the worldspace records of `Skyrim.esm`, off the main actor, and its cell loads
before the player is placed.

`MoveTo` on any other reference needs that reference and its target in the loaded cells. It
stores the target's position plus the offsets, and the target's rotation unless
`abMatchRotation` is false, as a transform change. The reference stays in the cell that owns
its record, so it draws at the new place only while that cell is loaded.

The `MQ101` fragment calls were read with the PEX disassembler into
`.logs/probe-mq101/functions.txt`.

### The frame time

The game keeps a whole-millisecond counter: the time since start, cut to whole milliseconds. The
frame time is this frame's counter minus the last frame's. A steady 60 frames a second gives 16,
17, 17, 16 ms, and a time of 0 is possible. The difference is unsigned, so a clock that runs
backwards gives a huge time, which the cap turns into 1/6 s. Each frame:

1. A time over 166.67 ms becomes exactly 1/6 s.
2. The capped time, without the multiplier, goes into the history.
3. The history is smoothed: (sum - min(largest, 0.05) - smallest) / (N - 2), over all N slots.
4. The smoothed time is kept as it is, and a copy times the global time multiplier.

The interface keeps a separate copy of this clock, with the same smoothing, for menu movies.

The history size N is `iUnstableFrameTimeHistorySize:Display` (default 8) while
`bCompensateUnstableFrameTime:Display` is on (default), else 0. Sizes 3 to 254 smooth; any other
size turns smoothing off. A new history starts with every slot at 0.016 s, so the first N frames
mix in that value. Nothing clears the history: not a load, not a menu. The global time multiplier
eases toward its target by 2% each frame.

Example, N = 8: seven frames of 0.02 s, then one of 0.15 s. The sum is 0.29; the largest gives up
0.05 and the smallest 0.02, so the time is (0.29 - 0.05 - 0.02) / 6 = 0.0367 s. One long frame is
spread over the next eight.

The timer stops while the window is not active, unless `bAlwaysActive:General` is set, and around
system message boxes. Then the frame time is 0 and nothing enters the history. The first frame after
that pause comes out as 1/6 s, and that time enters the history. A pausing menu does not stop this
timer: real times keep entering the history, and only the game's own frame time is 0 while game
systems are skipped.

The scaled smoothed time drives the game-hour clock (hours += time x timescale / 3,600, not while a
pausing menu is open), the player, the AI and actor updates, the dialogue greeting timers, and
physics, whose step is at most `fMaxTime` x the multiplier with the rest carried over. The script
machine's per-frame handlers get the smoothed time without the multiplier. No main system reads the
raw time.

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

The story choice "Helgen done" leaves the world as it is after the opening, without playing
it. It follows the game's own data. The start-up stage of `MQ101`, stage 0, has five log
entries. Each has one condition on the global `MQQuickstart`: the entry for value 0 is the
normal opening, and the entry for value 3 skips to the end of Helgen. That entry's fragment:

1. Moves the player to `HelgenEndMarker` and opens the race menu.
2. Shows a message box that asks who the player left with. The first button sets stage 1 of
   `MQ102A`, Hadvar's quest; the other sets stage 1 of `MQ102B`, Ralof's quest.
3. Sets stages 25, 26, and 1000 of `MQ101`, then stops the quest.

OpenSky starts `MQ101` without its start-up stage, so the player is not moved, and then sets
the same stages and stops it: stage 1 of `MQ102A` or `MQ102B`, then 25, 26, and 1000 of
`MQ101`, then the stop. The launcher's story choice gives the answer of the message box.
Three steps of the entry are not run: `AddRaceSpells` after the race menu, the removal of the
two opening music tracks, and the disable of the Helgen attack reference.

The player record itself holds a test kit, such as an iron sword, iron armour, torches, and
gold. Only the normal opening removes it, so a place start keeps it, and a starting items set
is added on top of it.

The entries and the fragment were read with `openskycli record show MQ101` and
`openskycli pex QF_MQ101_0003372B --function Fragment_27`.

## Load list

Load opens two lists in the movie: the characters, then the saves of one character. The
calls were read with the action disassembler.

| Movie calls | Arguments | OpenSky answers |
| --- | --- | --- |
| `PopulateCharacterList` | list, batch size | Fills the list with `text`, `id`, `flags`, then calls `onFillCharacterListComplete(true)` |
| `CharacterSelected` | id, flags, saving, list, batch size | Fills the list with the saves, then calls `onSaveLoadBatchComplete(true, n, n)` |
| `PrepSaveGameScreenshot` | index | Paints the save's picture, then calls `ScreenshotReady` |
| `IsOKtoLoad` | index | Calls `ConfirmOKToLoad` |
| `LoadGame` | index | Loads the save |

- Characters are sorted by their newest save. A save with no readable name is under
  `Unknown`.
- A save row has `text`, `fileNum`, `id`, `name`, `raceName`, `level`, `playTime`,
  `dateString`, `corrupt`, `obsolete`, and `flags`.
- The picture is an `img://BGSSaveLoadHeader_Screenshot` image of 192 by 108 pixels
  ([SWF image slots](as2-display-runtime.md)). The save thumbnail is scaled to it by
  nearest pixel. A save without one shows grey.
- The menu opens after the save list is read, because the movie reads Continue and Load
  once when it starts.
- The movie advances once per frame at its own frame rate, at most 4 movie frames per
  frame. A CLIK row press and a state change need these frames.
- Key focus follows the movie state: the main rows in `Main`, and
  `SaveLoadPanel_mc/List_mc` in `CharacterSelection` and `SaveLoad`. The characters and
  the saves share that one list.
- After a fill the list has no selected row, and a key does not move it. OpenSky selects
  row 0, so Accept works at once.
- The answers run after the movie event that asked, on the main actor. A list the movie
  passed is read back from the runtime's last arguments of that call.

## Save list

Each save carries a `SUMM` chunk with the character name, level, race, location, and play
time, and a `THMB` chunk with a 192 by 108 picture of the frame
([save container](../formats/opensky-save.md)). The list reads only these chunks and skips
the rest by length, so a large save lists fast. Play time is real time, carried from the
save that was loaded.

## Credits

Credits on the title menu plays `Interface\creditsmenu.swf` on the title menu's layer. The
movie makes `_root.CodeObj` itself and calls three functions on it, which the engine adds:

| Function | What OpenSky does |
| --- | --- |
| `requestCredits(field)` | Writes the text of `Interface\credits.txt` into `field`, without HTML tags |
| `getScrollSpeed()` | Returns `fCreditsScrollSpeed` (2 in the install) |
| `closeMenu()` | Gives the layer back to the title movie |

The engine then calls `onCodeObjectInit`, and the movie starts to scroll. Escape also ends
the credits. The facts were measured with `openskycli swf movie-probe`.
