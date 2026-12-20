---
type: Subsystem
title: Race menu
description: The race menu rows, the limited mode scripts open, how a chosen face becomes
  chargen morph weights, and what is not verified.
tags: [engine, ui, menu, actors, face]
---

# Race menu

The race menu edits the player's identity: race, sex, name, body weight, the face sliders,
and the nose, eye, and mouth types. The result is a `playerIdentity` world-state component
on the player, so the save carries it. Each step of a row stores the identity at once, so
the drawn head follows the slider. Closing the menu queues `OnRaceSwitchComplete` on the
player's scripts.

## Controls

The menu has the vanilla seven categories, each a filter flag on its controls: Race 1,
Body 2, Head 4, Face 8, Eyes 16, Brow 32, and Mouth 64. Each control's label is an `sRSM`
game setting, so it follows the game's language. The order was read from the movie's own
test list (`racesex_menu.swf`, `FaceChanges`), which names the callbacks the game uses.

| Category | Controls, in order | Data |
| --- | --- | --- |
| Body | Sex, Skin Tone, Weight | Tint type 6; `NPC_ NAM7` 0 to 100 |
| Head | Presets, Hair, Hair Color, Beard, Scars, Complexion, Dirt, Dirt Color, War Paint, War Paint Color, Laugh Lines, Forehead, Neck | `RPRM`/`RPRF`; `HDPT` hair, facial hair, scar; `AHCM`/`AHCF`; `FTSM`/`FTSF`; tint types 14, 7, 8, 13, 12 |
| Face | Nose Type, Nose Height, Nose Length, Nose Color, Jaw Width, Height, Forward, Cheekbone Height, Width, Cheek Color, Lower Cheek Color, Chin Width, Length, Forward, Chin Color | `NAMA` 0; `NAM9` 1, 0, 3, 2, 4, 5, 6, 14, 15, 16; tint types 10, 2, 9, 11 |
| Eyes | Eye Shape, Eye Color, Eye Height, Width, Depth, Eyeliner, Socket Upper, Socket Lower | `NAMA` 2; `HDPT` eyes; `NAM9` 7, 8, 17; tint types 3, 4, 5 |
| Brow | Brow Type, Height, Width, Forward | `HDPT` eyebrows; `NAM9` 9, 10, 11 |
| Mouth | Mouth Type, Mouth Height, Forward, Lip Color | `NAMA` 3; `NAM9` 12, 13; tint type 1 |

- A head part control lists the playable `HDPT` records of that type whose sex flag fits
  and whose valid-race `FLST` holds the race. Beard and scars start with "none".
- A colour control picks one of the mask's `TINC` colours, painted at its `TINV` value.
  Some records store `TINV` as a percent, so a value over 1 is divided by 100.
- War paint and dirt pick one mask of their type, or none, and then a colour for it.
- Complexion picks one of the race's `FTSM`/`FTSF` face texture sets, or the race default
  (`DFTM`/`DFTF`). It replaces the face part's diffuse, normal, and detail maps.
- A race or sex change brings that race's choices, and the face takes its first preset, so
  no part of the old race stays. A preset keeps the weight.
- Some presets have no skin tone layer (`TINP` 6), such as Redguard male, Dark Elf, and the
  female Nord and Breton, and no Khajiit or Argonian preset has one. Such a face takes the
  mask's `TIND` colour at the `TINV` of that colour's `TINC` entry. Every playable race
  lists its `TIND` colour among its `TINC` entries. The Creation Kit bakes faces the same
  way: `Hulda` has no skin tone layer, and her baked face tint (mean 213, 208, 209) matches
  the Nord female default (221, 221, 221). The Creation Kit wiki page "Tutorial Creating a
  Playable Race" describes the default and its blend value
  (<https://ck.uesp.net/wiki/Tutorial_Creating_a_Playable_Race>).
- A control the race offers nothing for is left out, so its slider does not show.
- The 19th `NAM9` value is the vampire morph; the menu does not show it.

The type ranges come from the chargen TRI of the race and sex's default face part. The world
load reads each TRI once and keeps its highest `NoseType`, `EyesType`, and `LipType` target.
Type 0 is the base shape. Measured on the install:

| Chargen TRI | Nose | Eyes | Lips |
| --- | --- | --- | --- |
| Human and elf male | 0 to 30 | 0 to 37 | 0 to 30 |
| Human and elf female (`FemaleHeadCharGen.tri`) | 0 to 30 | 0 to 28 | 0 to 30 |
| Khajiit and Argonian | 0 to 5 | 0 to 5 | 0 to 4 or 5 |

A TRI that cannot be read falls back to the female human ranges.

The game settings `iNoseMorphCount` (31), `iEyeMorphCount` (38), and `iLipMorphCount` (31)
count the types with type 0 included. They can only narrow a range, so a plugin that lowers a
count shortens its row. `iBrowMorphCount` (20) has no TRI targets to check, because brows are
head parts.

The real-data suite `FaceMorphCountRealDataTests` (`make test PLAN=RealDataAll`) checks every playable
race's chargen TRI against the counts and writes each difference to `.logs/face-morph-counts/`.
No TRI holds more types than its count allows. Each race's `MPAV` fields (UESP "Skyrim
Mod:Mod File Format/RACE", <https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/RACE>) set every
bit of their first two flag words in vanilla, so they do not limit the types.

The game's race menu has no Age control, although the `sRSMAge` label exists. Age shows only
through Complexion: each race's `FTSM`/`FTSF` list mixes complexion texture sets with age ones,
such as `SkinHeadMaleNordComplexion_Age40` and `SkinHeadMaleKhajiitOld`, and Complexion's range
is that list. Laugh Lines is a tint mask. Source: a clean-room read of `SkyrimSE.exe` on
2026-11-07; the movie's own test list also sends only one `ChangeFaceDetails` slider.

## Opening the menu

Before the race menu first opens, the player has no tint layers. The skin colour of the body,
the hands, and the head parts comes from the `Player` record's `QNAM`, each value times 255 and
truncated. The `Player` record (`00000007`) stores (0.655, 0.526, 0.478), so the skin is
(167, 134, 121). The record's own five tint layers are not used, and it has no `NAM9` face data.

When the menu opens, before any slider moves, the game:

1. resets the player's tint list from the race and sex: one entry per race tint layer, with the
   colour of the layer's default (`TIND`) and the strength of the preset whose colour (`TINC`)
   matches it, or 0 when none matches;
2. takes the first skin tone layer (`TINP` 6) and sets the skin colour from it;
3. builds the face tint picture from the list and applies the skin colour at once.

The skin colour per channel is `C × v + 127.5 × (1 − v)`, clamped to 0 ... 255, with `C` the
tone colour from 0 to 255 and `v` the strength from 0 to 1. Strength 1 gives the tone colour,
and strength 0 gives grey. A race with no skin tone layer gives grey 128. Example: the Nord male
skin tone layer is `TINI` 1 with the default colour `000E6E08` at strength 1, so the head has
that colour as soon as the menu opens.

A change of race, sex, or preset repeats the three steps and reloads the player's model. A head
preset brings its own tint layers. The face tint uses at most 16 layers, and only layers with a
strength above 0.

## Limited mode

`Game.ShowLimitedRaceMenu` hides the name and sex rows, and the race row disappears once
the player leaves it. Source: the Creation Kit wiki page "ShowLimitedRaceMenu". The limited menu
does not reset the tint list when it opens; the player keeps the current layers. Its Done asks
only "Finished?" ([Done](race-menu-done.md)).

## Chargen morphs

Each `NAM9` slider picks one of two targets of the head part's chargen TRI
([TRI](../formats/tri.md)) by its sign, with the absolute value as the weight. The order
starts from the xEdit and UESP field lists for `NPC_ NAM9`. A real-data probe then checked
it against baked FaceGen heads (below):

| Index | Negative | Positive |
| --- | --- | --- |
| 0 | `NoseShort` | `NoseLong` |
| 1 | `NoseDown` | `NoseUp` |
| 2 | `JawUp` | `JawDown` |
| 3 | `JawNarrow` | `JawWide` |
| 4 | `JawBack` | `JawForward` |
| 5 | `CheeksDown` | `CheeksUp` |
| 6 | `CheeksIn` | `CheeksOut` |
| 7 | `EyesMoveDown` | `EyesMoveUp` |
| 8 | `EyesMoveIn` | `EyesMoveOut` |
| 9 | `BrowDown` | `BrowUp` |
| 10 | `BrowIn` | `BrowOut` |
| 11 | `BrowBack` | `BrowForward` |
| 12 | `LipMoveDown` | `LipMoveUp` |
| 13 | `LipMoveIn` | `LipMoveOut` |
| 14 | `ChinThin` | `ChinWide` |
| 15 | `ChinMoveUp` | `ChinMoveDown` |
| 16 | `Overbite` | `Underbite` |
| 17 | `EyesBack` | `EyesForward` |
| 18 | | `VampireMorph` |

A `NAMA` value `n` selects the target `NoseType<n>` (field 0), `EyesType<n>` (field 2), or
`LipType<n>` (field 3). Field 1 is -1 or 0 and selects nothing. The TRI has no `Type0`
targets, so 0 in the other fields means the base shape, and -1 means none.

The probe (`ChargenMorphOrderRealDataTests`, run with `make test PLAN=RealData`) builds the face of
29 vanilla NPCs from `NAM9` and `NAMA` and compares it with the face shape in their baked
FaceGen mesh. For each slider it measures the error again with the sign flipped and with the
slider left out. Results are in `.logs/chargen-morph-order/fit.txt`:

- The built face is closer than the TRI base for every NPC, for example `Hulda` 0.128
  against 0.273 (root mean square distance in game units).
- Flipping makes the fit worse for all 18 sliders. Indices 2 and 15 needed the pair the
  other way round from the field lists, so the table above has `JawDown` and `ChinMoveDown`
  on the positive side.
- Index 11 (`BrowForward`) has the right sign but fits slightly better left out, so its
  weight scale is not confirmed.
- [WARNING] `NAM9` index 18 is `3.40282e+38` (the largest float) in most NPCs and 0 in some.
  OpenSky applies `VampireMorph` at weight 1 for any value above 0. The baked faces fit a
  little better with it at weight 1 even where the value is 0, so what the value means is
  not known.

Body weight blends the thin `_0` and heavy `_1` meshes linearly. Tint layers paint in record
order into a face tint picture, each as a straight blend of its mask, color, and strength
(`TINV` divided by 100). The fourth `TINC` byte is 0 in every vanilla NPC seen, for example
the `Player` record and `Hulda`, so it is not used as alpha.

A real-data probe rebuilt the face tint of six vanilla NPCs this way (`Ralof`, `Hadvar`,
`Ysolda`, `Belethor`, `Nazeem`, `Faendal`) and compared it with their baked
`facegendata\facetint` texture. The mean error was 1.5 to 2.8 out of 255 per channel. Their
skin tone layer covers the whole face at full strength, so the start colour does not matter
for them. NPCs with a weak skin tone layer show the start: from grey 127 the mean error is
1.4 to 2.9, and from white it is 28 to 129. Examples are `CWBattleGalmar` (strength 0),
`POIMageIlasTei` (32), `DA11Sanyon` (66), and `Jdatharr` (74). So the layers paint over grey
127, the neutral grey of the overlay blend.

## The drawn head

Once the player has an identity, the head is assembled from its parts instead of the baked
FaceGen head, because the baked head belongs to the record's race and face.

- Each head part whose `HDPT` names a chargen TRI (`NAM0` 2) gets one morph buffer per
  skinned mesh, set to the slider weights. The buffer is the one expressions use, so the
  vertex shader adds the deltas before skinning. A TRI whose vertex count differs from the
  mesh is skipped and logged.
- The tint masks are decoded on the CPU ([DDS](../formats/dds.md), "CPU decode") and painted
  into a face tint picture at the first mask's size. It uploads under a texture key named
  after the layers, so the same face reuses one upload. The face part keeps its color map and
  overlays the face tint, the same way an NPC's baked face overlays its `facetint` texture.
  Painting the layers straight over the color map instead makes the face the flat skin
  tone colour, much paler than the body.
- The body keeps the race skin texture. The skin tone layer (`TINP` 6) paints the face, and
  it also gives the body's skin tone, which an NPC stores as `QNAM`:
  `QNAM` × 255 = 127 + (colour − 127) × strength. This fits all 2168 NPCs in `Skyrim.esm`
  that have a skin tone layer, within 1.6 of 255: 1959 at strength 100, where `QNAM` is
  the colour, and 209 below it. For example, `KhajiitMalePreset10` has black at 50 and
  stores 63. 127 is the neutral grey of the skin shader's overlay blend, so a layer at
  strength 0 leaves the body texture as it is.
- Each head part's texture set adds its detail map (`TX04`), which the lit shader already
  reads for FaceGen faces. The player's complexion, or an NPC's `FTST`, replaces the face
  part's texture set.

## The race menu movie

Its calls were measured with `openskycli swf movie-probe`.

| Engine calls | Values |
| --- | --- |
| `SetPlatform`, `InitExtensions` | On the root, at start. The root forwards both to the panels |
| `SetCategoriesList` | The seven categories, each a name and its flag |
| `SetRaceList` | Per race: name, `RACE` `DESC`, and 1 for the current race |
| `SetOptionSliders` | Per slider: 8 values, the name, page flag, callback, minimum, maximum, value, step, and id |
| `SetNameText` | The character's name; `sPrisoner` until the player names them |
| `ShowTextEntry(true)`, then `ShowTextEntryField()` | Shows the name field, which is part of this movie, not `textentry.swf`. The field starts empty, takes focus, and the movie calls `SetAllowTextInput` |

| Movie calls | Effect |
| --- | --- |
| `ChangeRace` | Picks a race by its place in the list, then sends the lists again |
| A slider callback | Sets that control, clamped to its range. `ChangeWeight`, `ChangeDoubleMorph` (sliders), `ChangePreset` (`NAMA` types), `ChangeHeadPreset`, `ChangeHeadPart`, `ChangeHairColorPreset`, `ChangeFaceDetails` (complexion), `ChangeTintingMask`, and `ChangeSex` |
| `ZoomPC` | `true` frames the face, `false` the whole body |
| `PlaySound` | Plays the named `SNDR` descriptor, as every menu does |
| `ChangeName` | With the field's text: the name was accepted. With no argument: the field was cancelled. The field calls it when it accepts or cancels, and again with its text when its fade out ends |
| `ConfirmDone` | Starts [Done](race-menu-done.md), as the Done key does |

The engine calls these back:

| Callback | When |
| --- | --- |
| `HideLoadingIcon` | After each change is applied. Before it sends a change, the movie shows `LoadingIconInstance` and waits for the engine; without this call the icon stays |

Each `Set...List` call clears its list with `entryList.splice(0, entryList.length)` before
it fills it, so sending the lists again leaves one copy of each row.

A race, sex, preset, or war paint change moves other controls, so the engine sends the sliders
again.

The interface translation file has `$RACE` but no `$BODY` or `$HEAD`, and the movie only uses
`$RACE` as placeholder text, so the names must arrive as plain text. The movie does not change
their case.

`SetPlatform` makes each `CrossPlatformButtons` clip attach its key art. Without it, the buttons
show the placeholder text `TEXT`. An empty race description makes the movie print
"No race description for" and the race name.

The movie's Done button calls `ConfirmDone` only on a mouse click; its key handler does not
look at the Done key. So the engine reads that key itself. The button's art is the `XButton`
user event. The install's `controlmap.txt` binds `XButton` in its "Item Menus" context to the
Ready Weapon key, `R` on PC ([control map](../formats/controlmap.md)). That key starts
[Done](race-menu-done.md), as `ConfirmDone` does.

The name field's buttons are `onAccept` and `onCancel` on
`RaceSexMenuBaseInstance.RaceSexPanelsInstance.NameEntryInstance`, as in `textentry.swf`
([text entry](text-entry.md)). Its key handler takes no key, so the engine presses them.

Done, its question, and the name field are on [their own page](race-menu-done.md).

On PC the categories change only with a click on the arrows beside the category name. The
movie's key handler moves between categories only on a gamepad, with the triggers. The arrow keys,
`W`, and `S` move inside the open list, and `Tab` moves focus to the second list. While the race
menu or the title menu is open, the engine frees the mouse cursor so a click reaches the movie.

### Where a click lands

The drawn arrows are not the click areas. Each side of the category bar has an invisible click
area, and the movie changes the category on a click inside it. Observed in the reference game on
2026-11-15, at 1280 x 720 with the Body category open, clicking along the bar at y = 38 through
the bridge ([reference game](../tools/reference-bridge-probes.md#clicking-a-menu-and-playing-a-movie)):

| Stage x | What a click does |
| --- | --- |
| up to 544 | Moves one category to the left |
| 545 to 652, with the drawn left arrow at about 587 | Nothing |
| from 653, with the drawn right arrow at about 700 | Moves one category to the right |

So a click on the drawn left arrow does nothing, and a click on the drawn right arrow works.

The small arrows at both ends of a slider do nothing on a click either. A click on the slider's
track moves the thumb one step towards the click. For example, with the Dirt slider's thumb at
x = 235, a click on its right end arrow at x = 398 left it there, and a click on the track at
x = 300 moved it to x = 335.

Before it sends the lists, the engine checks that the movie built its category list. When it did
not, the movie closes and the engine rows stay in charge.

## The camera

The race menu has its own camera. It does not use the [dialogue camera](dialogue-camera.md).
Behaviour described from a clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-11-29,
checked against the `Interface` settings in the install.

### Two framings

The camera stands in front of the player, along the player's facing, and looks back at a base
point:

- In third person the base point is the player's eye, the point the camera looks at.
- In first person it is the player's position plus 128 x race height x 0.955 up.

There are two framings. Each puts the base point at a point on the screen, given as a share of
the width and height, and stands at a distance that scales with the screen's shape.

| Framing | Screen point | Distance | Aim lowered by |
| --- | --- | --- | --- |
| Face | (0.5, 0.4) | 100 x height / width | 4 units |
| Body | (0.5, 0.5) | 175 x height / width | 20 units |

At 16:9 the face framing stands about 56 units away and the body framing about 98. Both framings
then turn the camera 10 degrees to the left, counter-clockwise seen from above, about the world
vertical through the camera. The turn comes after the aim, so the player sits right of the
screen centre. The field of view does not change.

```mermaid
flowchart LR
  open["Menu opens: store the camera pose"] --> glideIn["Glide 1 s to the framing"]
  glideIn --> tabs["Tab change: ZoomPC glides 1 s"]
  tabs --> confirm["Confirm: glide 1 s back to the stored pose"]
  confirm --> closed["Menu closes"]
```

### Glides

- Opening stores the camera's pose. `ShowRaceMenu` glides to the face framing.
  `ShowLimitedRaceMenu` glides to the body framing.
- A glide takes 1 s. With t the share of the time gone, the eased share is
  s = (1 - cos(pi t)) / 2. The position moves in a straight line by s, and the rotation turns the
  short way by s.
- The movie calls `ZoomPC` on a tab change. The Race and Head tabs and the tabs after them pass
  true (face); the Body tab passes false (body). This is the only zoom: there is no free zoom.
- After a race or sex change reloads the model, the camera works out both framings again and
  snaps to the current one with no glide.
- On confirm the camera glides from where it is back to the stored pose. Only when that glide
  ends does the menu close and the normal camera take over.

### The player while the menu is open

- The player's behaviour graph gets the event `OffsetBoundStandingPlayerInstant`, a standing
  pose with no blend.
- The graph variable `LookAtOnGain` is set to 0.06. Closing puts the old value back. The event
  and the store and set run again after each model reload, such as a race or sex change. So
  after a reload the stored value is already 0.06, and closing leaves 0.06.
- The third-person body is drawn, even in first person. Closing hides it again if it was hidden.
- The player cannot turn the character. The mouse and the stick move the head's look target
  instead, a point 50 units from the eye:
  - Mouse: only while a button is held that was pressed with the cursor right of 0.45 of the
    screen width. A release ends it. Each step adds -dx/600 and -dy/300 to two values, each
    kept in -1..1.
  - Stick: the stick values are used directly. A push near the edge (length squared above 0.99)
    holds the target, and centring the stick does not reset it.
  - The two values give a turn of up to 120 degrees left or right and up to 30 degrees up or
    down around the player's model facing, not the camera.
- The framing uses the player's position and heading wherever the player is, so a seated
  player is framed where they sit.
- The race menu pauses the world: game time, AI, physics, and the sky stop, and every other
  actor is frozen. The menu itself steps the player's third-person and first-person behaviour
  graphs each frame on the real frame time, then updates the player's 3D and the menu camera. So
  the idle breathing and the head look keep moving. Each paused frame the player's face
  animation, expressions and morphs, is updated too. No other menu does this.
  Behaviour described from `SkyrimSE.exe` (SHA-256 `846efccf…402f`), through a clean-room read.

### Lights

The game defines a race menu light set of two lights, at (0.5, -600, 60.5) and (0.5, -150, 60.5),
with colour (0.98, 0.95, 0.83) and radius 1400, and dimmers 0.65 and 1.75. The set belongs to the
separate interface 3D scene, with its own camera, and its positions are in that scene's frame.
Nothing in the game turns the set on, so these lights never light the player.
Behaviour described from `SkyrimSE.exe` (SHA-256 `846efccf…402f`), through a clean-room read.

### In OpenSky

OpenSky builds the two framings, the glides, `ZoomPC`, and the body drawn in first person. The base
point is the first-person one, 0.955 of the capsule height above the feet, in both camera modes.
These parts differ:

- The menu closes at once, and the camera glides back after it, while the world runs again.
- A model reload does not snap: the glide follows the framing as it moves.
- Opening raises `OffsetBoundStandingPlayerInstant`, stores `LookAtOnGain` and sets it to 0.06,
  and closing puts the stored value back. A race or sex change does it again, as in the game.
- The head look replaces the view's look target in the graph's `TargetLocation`, 50 units from
  the eye along the model facing turned by the look. The stick is the right stick; a push
  shorter than 0.1 counts as centred and keeps the look. Mouse motion is in view points.
- While the menu is open the player's graphs step on the real frame time, as in the game. The
  face's expressions and morphs do not update while the world is paused.

`openskycli game state menu` shows `raceMenu.headLook`, the two look values from -1 to 1, while
the menu is open.
