---
type: Game Behaviour
title: Title menu and new game
description: The title menu movie, its backdrop, what the opening quest does at a new game, the title
  sequences and their timing, the frame time, and the load list and credits movies.
tags: [engine, ui, menu, save]
---

# Title menu and new game

The title menu shows Continue, New, Load, and Quit. Continue shows only when a save exists and loads
the newest one. Quit to Main Menu in the System menu returns here. Before the menu opens, the game
plays the Bethesda logo movie, `BGS_Logo.bik` ([movies](movies.md)).

## The vanilla movie

The menu draws `interface\startmenu.swf`, the game's own main menu. The movie:

- The menu clip is `/MenuHolder/Menu_mc`, with class `StartMenuObj`. Its row list is
  `MainListHolder/List_mc`. The list reacts to keys only while it has focus.
- Each row clip (`Entry0` and up) has its own `onRollOver`, which selects the row, and
  `onPress`, which picks it. So the cursor goes to the movie as a stage point, and the
  movie's hit test finds the row ([AS2 input](as2-input.md)). The rows sit at the
  right edge of the 1280 x 720 stage.
- The game fills the rows by calling the `sendMenuProperties` callback with 14 values.
  Flag 0 shows Quit. Flag 1 shows Continue and enables Load. Value 2 is the version text.
  The game ends its own version text with the `iUpdateESMVersion` setting.
  Flag 3 starts on the Press Start screen. Flag 9 skips the Bethesda.net login screen.
  The other flags show the DLC, Creations, Mods, Help, and console rows.
- A chosen row calls the game through `GameDelegate.call`: `CONTINUE`, `NEW`,
  `PopulateCharacterList` for Load, and `OpenCreditsMenu` for Credits. Quit first shows the
  movie's own confirm question, then calls `QuitToDesktop`.

The movie has `ConfirmNewGame` and `ConfirmContinue` callbacks, so the game can ask a question
before New and Continue. The game uses `sConfirmNewMods` when Creations are loaded. The game asks
before Continue only while a game is in progress: after a new game or a load in this run, the player
quit to the main menu. Both questions show in the movie's own question panel, not in a message box:
`sConfirmNew` is "Start a new game?" and `sConfirmContinue` is "Continue from your last saved
game?". The pause menu's Quit list reaches this menu ([system menu](system-menu.md#quit)).

## The backdrop

Behind the movie, the game draws the 3D logo `meshes\interface\logo\logo.nif` and the
smoke `meshes\interface\intmenufogparticles.nif` on black. It does not use a cell: it
builds the same small scene as a loading screen, with its own camera and lights
([loading screens](loading-screens.md#the-games-scene)).

| Part | Value |
| --- | --- |
| Camera | At (-50, 600, 80), looking at (-50, 0, 0), with +Z up |
| Field of view | The loading screen's 75, about 17 degrees wide |
| Logo | At the origin, turned 180 degrees about Z, scale 1; on a screen wider than 16:9 its scale shrinks by (16/9) / aspect |
| Smoke | At the origin, turned -180 degrees about Z |
| Light | The loading screen's three point lights; a black ambient light from every side |
| Image space | The `LSIS` default object, `LoadScreenIS` ([loading screens](loading-screens.md)) |

The logo has no inventory marker, so the 180-degree turn is all its rotation. Its bounds
run from 4 to 43 on X, so after the turn it sits 26 units to the camera's left.

The smoke volume is about 850 units wide, while the camera sees about 180 units across at
the logo. So only a small part of the smoke shows, mostly at the edges.

- The smoke's controllers start at 0 when the menu opens. There is no warm-up.
- The smoke model's emitter mesh is not drawn: all of its 538 vertices have alpha 0, and
  its shader sets `Vertex_Alpha`, so the palette lookup gives alpha 0. Only the particles
  show.
- Closing the title menu does not end the scene, and sends the smoke no event. The scene stays until
  a load starts. The start of a load closes every open menu, the title menu and its scene too, with
  no fade.
- The loading menu then opens the same kind of scene again, with its own model. It also puts up a
  solid black cover, with no fade time.
- At the end of a load the scene is gone within one or two frames. The black cover then stays 1.5 s
  and fades out over 1.0 s. After New from the title menu this fade does not start. The scripts of
  the opening quest do the fade ([title timing](#title-timing)).

## New game

The game itself starts the opening quest `MQ101` at the end of character start, at once and not
through the quest queue. The record is not flagged to start with the game. The start-game quests
start later, in the [start-game pass](../quests/story-manager.md#start-game-pass). The whole order
is on [the order in a new game](../scripting/script-lifetime.md#the-order-in-a-new-game).

The player has the spells of the player record from the start ([where spells come
from](../magic/spellcasting.md#where-spells-come-from)).

The quest's start-up stage has a fragment that moves the player to the reference in its
`PlayerStartMarker` alias, on the cart near Helgen, with `ObjectReference.MoveTo`. The
[move](../scripting/papyrus-moveto.md) happens at the start of the next frame. The fragment reads
each alias with `GetRef` ([quests](../scripting/papyrus-quests.md)).

The same fragment then calls `Game.FadeOutGame` and `Game.ShowTitleSequenceMenu`, and
`MQ101QuestScript` plays `Sequence1` to `Sequence4` with `Game.StartTitleSequence` before
`Game.HideTitleSequenceMenu`. The CK wiki says a sequence is "a given animation in the title
menu". `interface\titles.swf` draws these titles over the cart ride. Its first frame stops the
clips `sequence1` to `sequence4` on their own first frame, and the movie has no background, so
the world stays visible.

### Title timing

The start-up fragment waits 0.1 s, then calls `FadeOutGame(false, true, 14.0, 15.0)`. This fades in
from black: 14 s of black, then 15 s to full view. It then opens the titles and waits 4 s. The quest
script's timer then starts `Sequence1`, waits 5 s, starts `Sequence2`, waits 12 s, starts
`Sequence3`, waits 5 s, starts `Sequence4`, waits 10 s, and closes the titles. The movie runs at 30
frames a second, and each clip's own length ends its title; the timer only starts the next one.
The gaps between the titles are `RegisterForSingleUpdate` calls of `MQ101QuestScript`, not
`Utility.Wait` calls. The `Fader Menu` is open for all 29 s of the fade, and drops the menu keys
and hotkeys ([camera on a vehicle](../camera/vehicle-camera.md#looking-around-while-seated)).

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

A timer ends in the first script update where the clock has reached its end. Its end is set from
the clock at the moment the script registers it. So the 36 s of waits behind the titles take 37.5 s
at a steady 60 frames a second:

| Script wait | Frames at 60 a second |
| --- | --- |
| 4 s | 250 |
| 5 s, twice | 313 each |
| 12 s | 750 |
| 10 s | 625 |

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

In seconds of script time from the moment the titles open:

```mermaid
gantt
    dateFormat x
    axisFormat %S
    section Script timer
    Titles open, wait 4 s :0, 4000
    Wait 5 s :4000, 9000
    Wait 12 s :9000, 21000
    Wait 5 s :21000, 26000
    Wait 10 s :26000, 36000
    section On screen
    Sequence1 :4000, 8500
    Sequence2 :9000, 13500
    Sequence3 :21000, 26500
    Sequence4 :26000, 31500
```

A fade in raises the alpha from 0 to 1 while a 23-pixel blur shrinks to 0. A fade out lowers
the alpha to 0 while the blur grows back to 23 pixels. The clip then stops on an invisible
frame.

The quest script's waits count the capped real-time clock, so the gaps between the titles grow only
through the 166 ms cap and the lost fractions of a millisecond. The titles end at a fixed place on
the cart's road ([cart ride](../world/opening-cart-ride.md#titles-and-the-road)).

The horses pull the carts with their riders from the start, through the Helgen gate, and into
Helgen.

The cart horses stand until stage 15. Each horse alias (`CartHorse1`, `CartHorse2`) lists its
packages in this order: `MQ101StayAtCurrentLocationExterior` (stage 60 or more), Patrol5 to
Patrol1, then `DefaultStayAtCurrentLocationSkipFallout` with no conditions. Before stage 15 no
patrol passes, so the last package holds the horse in place. The start-up stage enables the
horse, moves everyone, fades in, and opens the titles; it sets no stage. Stage 10, with
`GameHour` 7, is set by another fragment. Stage 12 is set when all the starting cells have loaded,
and stage 15 follows 2 s after it ([cart ride](../world/opening-cart-ride.md#packages-by-stage)).

| Package | Stages | Preferred speed |
| --- | --- | --- |
| `MQ101CartHorse1Patrol1` | 15 to 19 | 3, fast walk, 173.84 units a second |
| Patrol2 | 20 and more | 0, walk |
| Patrol3 | 22 and more | 0, walk |
| Patrol4 | 30 and more | 0, walk |
| Patrol5 | 37 to 59 | 0, walk |

The patrols use the `PatrolStaticPathing` template. Patrol1's flags are `0x00103008`: maintain speed
at goal, use preferred speed, `0x1000`, and ignore combat. The horse race is `CartHorseRace`. Its
movement type `Horse_Default_MT` walks at 125.11 and runs at 450. The race menu then opens where
`MQ101` calls `Game.ShowRaceMenu` ([race menu](race-menu.md)), in Helgen after the cart scene, as in
the game.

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

## The opening, done

The start-up stage of `MQ101`, stage 0, has five log entries. Each has one condition on the global
`MQQuickstart`: the entry for value 0 is the normal opening, and the entry for value 3 skips to the
end of Helgen. That entry's fragment:

1. Calls `SetInChargen(false, false, false)`, moves the player to `HelgenEndMarker`, and fades in
   over 1 s. It opens the race menu, with a wait of 1 s before and after it, and then calls
   `AddRaceSpells`.
2. Shows a message box that asks who the player left with. The first button sets stage 1 of
   `MQ102A`, Hadvar's quest; the other sets stage 1 of `MQ102B`, Ralof's quest.
   The chosen companion moves to `HelgenFriendMarker`.
3. Sets stages 25, 26, and 1000 of `MQ101`, removes the music types `MUSDungeonChargen` and
   `MUSCombatBossChargen`, disables the reference in the property `ExtHelgenAttackASREF`, then stops
   the quest.

`AddRaceSpells` of `MQ101QuestScript` first removes Conjure Familiar, Sparks, and Fury from the
player. Then it gives Conjure Familiar to a Breton, Sparks to a Dark Elf, and Fury to a High Elf.
Every other race gets nothing.

The player record itself holds a test kit, such as an iron sword, iron armour, torches, and gold.
Only the normal opening removes it.

## Load list

Load opens two lists in the movie: the characters, then the saves of one character.

| Movie calls | Arguments |
| --- | --- |
| `PopulateCharacterList` | list, batch size |
| `CharacterSelected` | id, flags, saving, list, batch size |
| `PrepSaveGameScreenshot` | index |
| `IsOKtoLoad` | index |
| `LoadGame` | index |
| `DeleteSave` | index |

- A save row has `text`, `fileNum`, `id`, `name`, `raceName`, `level`, `playTime`,
  `dateString`, `corrupt`, `obsolete`, and `flags`.
- The picture is an `img://BGSSaveLoadHeader_Screenshot` image of 192 by 108 pixels
  ([SWF image slots](as2-display-runtime.md)).
- The movie reads Continue and Load once when it starts.
- Key focus follows the movie state: the main rows in `Main`, and
  `SaveLoadPanel_mc/List_mc` in `CharacterSelection` and `SaveLoad`. The characters and
  the saves share that one list.
- After a fill the list has no selected row, and a key does not move it.
- In the list of saves, the X key or button asks the movie's own question, "Delete this save?".
  Accept calls `DeleteSave`, and the movie takes the row out of its list itself.
- `OnDeleteSaveUISanityCheck(hasRecentSave, canLoadGame)` updates the main rows after a delete.
  Without a recent save the movie removes the Continue row, and without any save to load it greys
  the Load row. The movie facts were read from its action list.

## Credits

Credits on the title menu plays `Interface\creditsmenu.swf` on the title menu's layer. The movie
makes `_root.CodeObj` itself and calls three functions on it, which the game adds:
`requestCredits(field)`, `getScrollSpeed()`, and `closeMenu()`. The scroll speed is
`fCreditsScrollSpeed` (2 in the install). The movie then starts to scroll after `onCodeObjectInit`.
Escape also ends the credits.
