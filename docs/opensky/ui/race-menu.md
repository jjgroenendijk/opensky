---
type: Subsystem
title: Race menu
description: How OpenSky stores the player's identity, draws the head from its parts, and drives the race menu, with what is not verified.
tags: [engine, ui, menu, actors, face]
---

# Race menu

The game's race menu is on [the Skyrim page](../../skyrim/ui/race-menu.md).

The result is a `playerIdentity` world-state component
on the player, so the save carries it. Each step of a row stores the identity at once, so
the drawn head follows the slider. Closing the menu queues `OnRaceSwitchComplete` on the
player's scripts.

`ChangeName` answers the name field, and only while the field is up. The movie sends its text again
when the field has faded out, and that late call is dropped.

The world
load reads each TRI once and keeps its highest `NoseType`, `EyesType`, and `LipType` target.

A TRI that cannot be read falls back to the female human ranges.

The real-data suite `FaceMorphCountRealDataTests` (`make test PLAN=RealDataAll`) checks every playable
race's chargen TRI against the counts and writes each difference to `.logs/face-morph-counts/`.

## Chargen morphs

The probe (`ChargenMorphOrderRealDataTests`, run with `make test PLAN=RealData`) builds the face of
29 vanilla NPCs from `NAM9` and `NAMA` and compares it with the face shape in their baked
FaceGen mesh. For each slider it measures the error again with the sign flipped and with the
slider left out. Results are in `.logs/chargen-morph-order/fit.txt`:

- The built face is closer than the TRI base for every NPC, for example `Hulda` 0.128
  against 0.273 (root mean square distance in game units).
- Flipping makes the fit worse for all 18 sliders. Indices 2 and 15 needed the pair the
  other way round from the field lists, so the table has `JawDown` and `ChinMoveDown`
  on the positive side.
- Index 11 (`BrowForward`) has the right sign but fits slightly better left out, so its
  weight scale is not confirmed.
- [WARNING] OpenSky applies `VampireMorph` at weight 1 for any value above 0. The baked faces fit a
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
- The tint masks are decoded on the CPU ([DDS](../rendering/dds.md), "CPU decode") and painted
  into a face tint picture at the first mask's size. It uploads under a texture key named
  after the layers, so the same face reuses one upload. The face part keeps its color map and
  overlays the face tint, the same way an NPC's baked face overlays its `facetint` texture.
  Painting the layers straight over the color map instead makes the face the flat skin
  tone colour, much paler than the body.

- The body keeps the race skin texture. The skin tone layer (`TINP` 6) paints the face.

- Each head part's texture set adds its detail map (`TX04`), which the lit shader already
  reads for FaceGen faces. The player's complexion, or an NPC's `FTST`, replaces the face
  part's texture set.

While the race
menu or the title menu is open, the engine frees the mouse cursor so a click reaches the movie.

Before it sends the lists, the engine checks that the movie built its category list. When it did
not, the movie closes and the engine rows stay in charge.

## Camera

OpenSky builds the two framings, the glides, `ZoomPC`, and the body drawn in first person. The
third-person base point is the point the player's own camera turns around.

- Opening raises `OffsetBoundStandingPlayerInstant`, stores `LookAtOnGain` and sets it to 0.06,
  and closing puts the stored value back. A race or sex change does it again, as in the game.
- The head look replaces the view's look target in the graph's `TargetLocation`, 50 units from
  the eye along the model facing turned by the look. The stick is the right stick; a push
  shorter than 0.1 counts as centred and keeps the look. Mouse motion is in view points.

While the menu is open the player's graphs and face step on the real frame time, as in the game.
Only the player's face gets this time, on top of the animation clock that the pause stops.

`openskycli game state menu` shows `raceMenu.headLook`, the two look values from -1 to 1, while
the menu is open.

## Commands

- `openskycli swf movie-probe` measures the calls of the race menu movie.
