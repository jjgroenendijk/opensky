---
type: Game Behaviour
title: Gameplay HUD
description: How the vanilla hudmenu.swf becomes the gameplay HUD - the movie functions
  and argument shapes, compass heading mapping, authored placeholder clips, HUD modes, and the HUD
  under menus.
tags: [rendering, ui, swf, hud]
---

# Gameplay HUD

The gameplay HUD is the vanilla `Interface\hudmenu.swf`.

## The movie's functions

The public SWF format does not describe this GFx contract.

| Function | What the game sends |
| --- | --- |
| `SetCrosshairEnabled` | Keeps the vanilla crosshair visible |
| `SetHealthMeterPercent`, `SetMagickaMeterPercent`, `SetStaminaMeterPercent` | A percent, 0 to 100. The game clamps the fraction to 0 to 1 and multiplies it by 100, so 0.75 reaches the movie as 75 |
| `SetCrosshairTarget` | The interaction prompt, such as `Open <door name>`, or an empty hidden target |
| `CompassTargetDataA` | Four numbers per marker: heading, Flash `_alpha`, the movie's own marker type value, and Flash scale |
| `SetCompassMarkers` | Applies that array |
| `SetCompassAngle` | The camera heading. Also keeps the compass visible |

Which markers the array holds, with their alpha and scale, is on the page about [compass
markers](compass-markers.md). The marker field order comes from the movie's own reader of
`CompassTargetDataA`. Alpha and scale use Flash's 0 to 100 property units. The meters are fed from
the actor value store, and the prompt from [interaction](../world/interaction.md).
Heading zero is north (world +Y), and east (+X) is 90. A local visual check confirmed that heading
zero centers the movie's north marker, and that publishing a prompt does not move the compass.

## The start of the movie

The game calls the movie's `InitExtensions` once, before any other function. It does three things:

- It pins each part to an edge of the screen, 15 pixels inside
  ([stage](as2-display-runtime.md#stage)): the health bar to the bottom, the Magicka bar to the
  bottom left, the stamina bar and the arrow count to the bottom right, the location name to the top
  right, the messages to the top left, and the compass and the enemy's health to the top. The quest
  updates keep their distance to the compass.
- It lets the prompt grow downwards with its lines, and the subtitles grow upwards.
- It registers the functions below as callbacks.

At 1280 x 720, the middle of the compass is 37 pixels from the top. Without the call it would be at
72, and a prompt with three lines would show two.

## The activate prompt

`SetCrosshairTarget` takes ten arguments:

| Argument | Meaning |
| --- | --- |
| `abActivate` | The target can be activated. False hides the text and the button |
| `aName` | The [text](activate-prompt.md): the verb, a new line, the name, and sometimes a third line |
| `abShowButton` | Shows the button. False for a target only telekinesis can reach |
| `abTextOnly` | True for a target only telekinesis can reach: the name shows, and the crosshair stays the same |
| `abFavorMode` | The player gives a follower an order |
| `abShowCrosshair` | The crosshair setting |
| `aWeight`, `aCost` | The item's weight and gold value; `undefined` for a target that has none |
| `aFieldValue`, `aFieldText` | The [item stat](#crosshair-item-stat) and its label |

The weight and the value are those of one piece, also for a stack. The value counts tempering and
enchantment. Arrows, bolts, and lockpicks send a weight of 0
[outside Survival Mode](../items/inventory-equipment.md#items-with-no-weight). The movie shows the
weight with at most one decimal, and the value rounded.

The button is the [picture of the key](activate-prompt.md#the-picture-of-the-key) bound to Activate,
E by default, left of the text. The game sends the key with `RefreshActivateButtonArt` when the
controls or the device change.

The prompt hides when nothing is targeted, when Activate is disabled, when a perk refuses the
target, when the target gives no text, and when the target is an actor that fights the player. For
such an actor `abActivate` and `abShowButton` are false and the name is empty. It keeps its prompt
while the player gives an order, and when a script allowed its dialogue while it bleeds out
(`AllowBleedoutDialogue`). A menu does not clear the prompt; its HUD mode hides it.

### An empty container

When a container holds nothing the player could see, the [third
line](activate-prompt.md#the-third-line) is a small diamond picture and the text of `sEmpty`
("Empty"). It takes the place of a lock's level, also when the container is locked, and shows with
every verb. The player need not have opened the container before.

- Items with no name, items marked non-playable, and lights that cannot be carried do not count. The
  worn items of a corpse do.
- The game does not roll a container's levelled lists for the prompt. Until its inventory exists, the
  counts in its record decide, hidden items and levelled lists included.
- A corpse shows it only with Search, and not while a weapon, shield, torch, or staff that it dropped
  still lies in the world. An ash pile follows its body. A living actor never shows it.

## Crosshair item stat

The movie adds a field line only when `aFieldValue` is not `undefined`, and formats it as the rounded
number and the label. The labels are `sHUDDamage` ("DAMAGE") and `sHUDArmorRating` ("ARMOR RATING").

| Item | Number | Label |
| --- | --- | --- |
| Weapon | The damage the player would do with it, with skill, tempering, and perks | `sHUDDamage` |
| Ammunition | The damage by the same rule, for the ammunition alone; the equipped bow is not added | `sHUDDamage` |
| Armour and shields | The rating for the player, with the skill for its weight class, tempering, and perks | `sHUDArmorRating` |
| Clothing and jewellery | 0 | `sHUDArmorRating` |
| Anything else | No number: the field is `undefined` | None |

The weapon and ammunition number is also multiplied by the player's attack damage multiplier. The
numbers do not depend on what the player has equipped.

The "To" line of an [automatic door](../world/doors.md#automatic-doors) is a separate HUD line, not
the crosshair prompt.

## Authored placeholder clips

The installed movie starts with authoring samples visible under
`/HUDMovieBaseInstance/RolloverInfoInstance` and `/HUDMovieBaseInstance/SubtitleTextHolder`. They
show raw font markup and `Dialogue Line 1Dialogue Line 2`.

`/HUDMovieBaseInstance/GrayBarInstance` is the thin line between an item's name and its weight and
value, just below the crosshair. It is visible from the first frame too.

The meters are the clips `/HUDMovieBaseInstance/Health`, `Magica`, and `Stamina`, as spelled in the
movie.

## HUD modes

The movie hides and shows its parts by HUD mode. `/HUDMovieBaseInstance.HudElements` lists the
elements, and each element has a `true` field for every mode it shows in, such as `All`,
`StealthMode`, or `CartMode`. `ShowElements(mode, show)` on `/HUDMovieBaseInstance` puts a mode on
the movie's mode stack when `show` is true, and takes it off when `show` is false. An element shows
only when the top mode is one of its modes. After `StealthMode` and then `CartMode` are put on,
taking off `StealthMode` leaves `CartMode` on top.

The movie names 14 modes. "Item info" is the activate button, the item name and info, and the gray
bar between them. The Creation Kit wiki notes that disabling movement during cart mode loses cart
mode until movement comes back ([SetHudCartMode](https://ck.uesp.net/wiki/SetHudCartMode_-_Game)).

## The sneak eye

The sneak eye, or stealth meter, shows while the player sneaks, does not swim, and does not ride.
The game tests this every frame. Showing and hiding play `FadeIn` and `FadeOut` in the movie. When
the eye shows, its openness jumps to the present target.

| Player | Target value, 0 to 100 |
| --- | --- |
| Not in combat | 100 when the best [detection](../ai/detection.md) value of any counted actor is over 0, otherwise 0 |
| In combat | 100 minus the whole part of the lowest stealth points that any combat group holds for the player, never under 0 |

With no stealth point record the points count as 100, so the eye is closed. Example: in combat with
40 stealth points left the target is 60. Only combat can hold the eye half open. Outside combat it
only passes through the middle.

**Counted actors** are living, active actors near the player with full AI. The player's teammates,
the actors that the player commands, and actors with the
[stealth meter flag](../scripting/papyrus-script-state.md#stealth-meter-flag) do not count.

**Speed.** Each HUD update moves the eye by 30 % of the difference, as a whole number. When that is
under 1, the eye jumps to the target. So the speed is per frame, not per second. Example, from 0 to
100: 30, 51, 65, 75, and so on. From 100 to 0 takes 12 updates.

**The movie.** `/HUDMovieBaseInstance/StealthMeterInstance` holds the eye clip `SneakAnimInstance`
and the text clip `SneakTextHolder`. The text field is `SneakTextInstance`, in the clip
`SneakTextClip` of the text clip. `StealthMeterInstance` has the labels `FadeIn` and `FadeOut`, and
the text clip has the label `Start`. The eye clip has 120 frames. The frames 1 to 101 are the eye,
with the label `invisible` on frame 1 and `visible` on frame 100.

`FadeIn` and `FadeOut` change only alpha. The eye and its text are light grey, in combat and when
detected too. Only the [alert look](#the-alert-look) makes them red.

The eye clip goes to the frame whose number is the whole part of the shown value × 1.01. The game
sends the text `$HIDDEN` when the moving value reaches 0, and `$DETECTED` when it reaches 100. Each
plays the clip's `Start` animation, and the words come from the interface translation files. Between
0 and 100 no new text is sent, so the HUD has no "CAUTION" text. `Skyrim.esm` holds the settings
`sSneakHidden` "[HIDDEN]", `sSneakCaution` "[CAUTION]",
`sSneakDetected` "[DETECTED]", and `sSneakDanger` "[DANGER]". Nothing is known that uses them.

## The alert look

The clip `/HUDMovieBaseInstance` has two frames:

| Frame | Label | Sneak eye | Crosshair |
| --- | --- | --- | --- |
| 1 | `Normal` | Its authored light grey | The normal clip |
| 2 | `Alert` | Red: each colour times 0.5, plus 0.50 red and 0.10 green | Another clip, red in the same way |

The movie's start script goes to `Alert` once, keeps the crosshair of that frame as
`CrosshairAlert`, goes back to `Normal`, and keeps that one as `CrosshairInstance`.

The HUD goes to `Alert` in one case: the player casts a spell or staff with the delivery "target
location", such as a summon or a rune, and the place it aims at is bad. The game tests the aim every
200 ms while the cast is active, and each time sends the HUD to `Normal` or `Alert`. Then the movie's
`ValidateCrosshair` runs. With such a cast in both hands, only the hand that started first is tested.
When the last one ends, the HUD goes to `Normal` at once. The place is bad when:

- the aim hits nothing within the spell's range, or
- an effect with a projectile hits something that is not a static object, terrain, or ground, such as
  an actor or a loose item, or
- the aim gives one more result whose meaning is `[unknown]`.

## HUD under menus

The main menu is the exception to what the HUD shows, not to whether it is open. When the game
closes all menus, for example on a quit to the main menu, it keeps the HUD open, and the main menu
does not hide the menus below it. Even so, the title screen shows no compass, crosshair, or meters.
What hides them there, and what shows them again when a game starts or loads, is not known yet.

The game keeps drawing the HUD under every menu. No menu closes it. A menu changes only the HUD
mode: when it opens it puts its mode on the movie's stack through `ShowElements(mode, true)`, and
when it closes it takes the mode off. The movie decides which parts each mode shows. Mode changes
are queued and applied in order on the HUD's next update. The updates go on under most menus, also
while the game is paused. They stop while the journal or the sleep and wait menu is open.

| Menu | Mode |
| --- | --- |
| Dialogue | `DialogueMode`; see below |
| Barter, container, gift, inventory, magic, crafting stations | `InventoryMode` |
| Lockpicking | `InventoryMode`, once its movie has loaded |
| Training | `BarterMode`; no other menu uses it |
| Tween menu | `TweenMode`, put on when the menu shows |
| Journal and system menu (`Quest_Journal`) | `JournalMode` |
| Map | `WorldMapMode` |
| Book and note | `BookMode` |
| Sleep and wait | `SleepWaitMode` |
| Favourites, level-up, skills, console, message box, loading screen | No mode |

No mode means that the crosshair and the activate prompt stay drawn. To pause the game or to show a
cursor hides nothing.

Dialogue hides itself under a menu that pauses the game, such as barter, gift, or a container
opened from a conversation. Its movie turns invisible, `DialogueMode` comes off, and dialogue
ignores input. When no pausing menu is left open, the movie shows again and `DialogueMode` goes
back on. A hide message with the fade flag first calls the movie's `StartHideMenu` and waits for
its `FadeDone` call.

Modes stack. With the Tween menu open, opening the inventory puts `InventoryMode` above
`TweenMode`, and closing the inventory leaves `TweenMode` on top. While the loading screen is
open, the HUD ignores its data updates but still applies mode changes.

The map fades the screen as it opens and closes. The map transition time is 0.75 s by default.
The fade on opening lasts 0.7 times that, 0.525 s; the fade on closing 0.75 times, 0.5625 s. Both
are skipped while every menu is being closed at once, such as when a loading screen starts.

Some modes follow the player, not a menu:

| Mode | On while |
| --- | --- |
| `StealthMode` | The player sneaks. The stealth meter has [its own rule](#the-sneak-eye) |
| `Swimming` | The player swims; checked on every HUD update |
| `MovementDisabled` | Player movement is disabled; not changed while dialogue is open |
| `HorseMode` | The player rides |
| `WarHorseMode` | The player rides and draws a weapon; off when the weapon is sheathed or the player dismounts |
| `VATSPlayback` | A kill camera plays |
| `CartMode` | A script turns it on |
| `Favor` | Follower command mode, below |

`Favor` follows an actor's doing-favour state, which `Actor.SetDoingFavor` also sets. When the state
turns on, any other commanded actor is released, this actor becomes the commanded one, a 40 s wait
timer starts, and the HUD adds the favour input context. When it turns off, the commanded actor is
cleared and the context goes. The HUD itself ends favour mode on `Cancel` or when it is hidden.

The HUD resets when a loading screen ends while the HUD is open: after a new game, a load, a door,
or fast travel. A cell change without a loading screen does not reset it. The reset:

1. empties `MessagesInstance.MessageArray` and `ShownMessageArray`;
2. clears the tutorial hint to empty text and the subtitle to one space;
3. empties `HUDModes` and puts `All` on;
4. puts `Favor` on when the player still commands an actor, `HorseMode` when the player rides,
   `WarHorseMode` when the player rides with a weapon out, and `MovementDisabled` when movement is
   disabled.

The HUD root's alpha is the HUD opacity setting times 100. The game sends it when the player changes
the option or sets the display options back to default. `SetCrosshairEnabled` passes the crosshair
setting.

## Timing

The HUD movie's timeline runs by real time, also while a menu pauses the game. The timeline matters
because the movie animates its own changes. A tutorial hint hidden with `ShowTutorialHintText("",
false)` does not vanish at once: it starts a fade-out that takes movie frames. The hint is still
fully drawn after 0 and 1 movie frames and gone after 40. Notification lines from `ShowMessage` fade
out the same way.

The HUD movie asks the game for key art with `GetButtonFromUserEvent`, as the help menu does. A
hint such as `Use [Look] to look around.` shows the key bound to `Look` in place of the tag.

## Parts each menu mode shows

Which parts each menu mode shows comes from the movie's element list:

| Mode | Shows |
| --- | --- |
| `InventoryMode`, `TweenMode`, `BookMode` | Messages, quest updates |
| `DialogueMode` | Messages, quest updates, compass |
| `BarterMode` | Messages, quest updates |
| `WorldMapMode` | Messages |
| `JournalMode`, `SleepWaitMode` | Nothing: no element names them |
| `Favor` | All but the three meters |
