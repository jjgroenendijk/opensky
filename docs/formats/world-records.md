---
type: File Format
title: World records (WRLD, CELL, STAT, placeable objects, flora, workbenches)
description: Layouts of worldspaces, cells, statics, and placeable base objects with their
  sounds.
tags: [format, plugin, records, worldspace, cell, reference]
---

# World records

These records build a cell: the worldspace, the cell, and the base objects placed in it. The
placed references are on [placed references](placed-references.md). Shared decode
rules are on [record decoders](records.md).
How a cell becomes a scene is on [cell scene](../engine/cell-scene.md).

Sources: UESP "Skyrim Mod:Mod File Format" pages `/WRLD`, `/CELL`, `/STAT`,
`/MSTT`, `/TREE`, `/FLOR`, `/FURN`, `/ACTI`, `/TACT`, `/CONT`, and `/DOOR`
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format>), and xEdit `dev-4.1.6`
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/fd1e36020b2b5b6217e553dc0038983146a2e2dd/Core/wbDefinitionsTES5.pas).
Water fields are on [water](water.md) and lighting fields on
[lighting](lighting.md).

## WRLD

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID, for example `Tamriel` |
| `FULL` | lstring | name, for example `Skyrim` |
| `WNAM` | FormID | parent worldspace |
| `PNAM` | uint16 | what the parent passes down |
| `DATA` | uint8 | flags |
| `DNAM` | float32[2] | default land height and water height |
| `CNAM` | FormID | climate (`CLMT`) |
| `NAM2` | FormID | default water (`WATR`) |
| `ZNAM` | FormID | default music type (`MUSC`); null means no worldspace music |
| `XEZN` | FormID | default encounter zone (`ECZN`) |

`DATA` flags: `0x01` small world, `0x02` no fast travel, `0x08` no LOD water, `0x10` no
landscape, `0x20` no sky, `0x40` fixed dimensions, `0x80` no grass. Some of them in play:

- `0x01`: only the world map reads it. While the map is drawn, distant (LOD) water is off
  for a small world, as for an interior. In play, distant water does not test this flag.
- `0x08`: without it, the game sets up distant water at the `NAM4` height, with the parent's
  water type when the world takes its water data from the parent. Distant water in play
  depends on this flag and `NAM4` only.
- `0x10`: the world has no ground. A land height lookup gives nothing (the default -2048), every
  land quadrant counts as hidden, so the land meshes are culled, a cell's physics bounds leave the
  land out, and actors are neither pushed up 32 units onto the land nor snapped to it. Distant LOD,
  LOD water, and the world map do not read it. Only `LabyrinthianMazeWorld` and
  `DLC2ApocryphaWorld` set it.

The other fields, such as `RNAM`, `MNAM`, `NAM0`/`NAM9`, and the LOD fields, are in
[WRLD extras](#wrld-extras). A world children group with the exterior cells follows the record
([ESM](esm.md)).

`PNAM` flags say which categories a child worldspace takes from its `WNAM` parent instead of
its own fields. Source: xEdit `wbDefinitionsTES5.pas` (commit above), the `PNAM` flags of
`WRLD`. The Creation Kit wiki page "World Spaces"
(<https://ck.uesp.net/wiki/World_Spaces>) says a child uses its parent's landscape.

| bit | meaning | what OpenSky takes from the parent |
| --- | --- | --- |
| `0x01` | use land data | default land and water height, and the `LAND` of a cell that has none |
| `0x02` | use LOD data | the distant LOD files, under the parent's name |
| `0x04` | use map data | the world map, its markers, and fast travel |
| `0x08` | use water data | the default water type |
| `0x10` | use climate data | the climate, so the weather |
| `0x20` | use image space data, which xEdit marks unused | not read |
| `0x40` | use sky cell | whether a sky is drawn: the parent's "no sky" flag `0x20` |

A parent can have its own parent, so OpenSky walks up while the flag is set, and stops at a
cycle. The vanilla city worlds (`WhiterunWorld`, `SolitudeWorld`, `WindhelmWorld`) set
`0x7F` under Tamriel, and have no LOD folder of their own under `meshes/terrain`.
`RiftenWorld` sets `0x77`. All of these set `0x40`, so their sky follows Tamriel.
`MarkarthWorld` sets `0x44` and has its own LOD and its own `LAND` records. The cells of
the `0x7F` cities (and `RiftenWorld`) have no `LAND` record, observed with `openskycli cell`
on the install. Their ground is the parent's `LAND` at the same grid cell, so OpenSky draws
that one when a cell has none.

`Skyrim.esm` has 37 worldspaces. Tamriel has 11,187 cells.

## CELL

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `FULL` | lstring | name (interior cells) |
| `DATA` | uint16 or uint8 | flags |
| `XCLC` | int32 x, int32 y, uint32 flags | grid position (exterior cells) |
| `XCLW` | float32 | water height |
| `XCWT` | FormID | water type (`WATR`) |
| `XCLL` | struct | lighting |
| `LTMP` | FormID | lighting template (`LGTM`) |
| `XCLR` | FormID array | regions (`REGN`) |
| `XCAS` | FormID | acoustic space (`ASPC`) |
| `XEZN` | FormID | encounter zone (`ECZN`) |
| `XLCN` | FormID | location (`LCTN`) |
| `XOWN` | FormID | owner, an NPC_ or FACT |
| `XRNK` | int32 | owner faction rank |

`DATA` flags: `0x01` interior, `0x02` has water, `0x08` no LOD water, `0x80` show sky; UESP
lists more. UESP notes that some records store one byte only, and the game accepts a 1-byte
`DATA`. At load the game changes three bits:

- A cell without `0x01` (an exterior cell) always gets `0x02`.
- `0x10` is never taken from the file. The cell keeps the value it already has in memory, so
  the bit is the game's own state.
- `0x40` is cleared. The Creation Kit marks a hand-changed cell with it, so it changes nothing
  in play.

`0x80` (show sky) and `0x100` (use sky lighting) set the sky of an interior cell:

| Flags | Sky |
| --- | --- |
| neither, or `0x100` alone | No sky |
| `0x80` | Sky dome, clouds, stars, and moons, with no sun; light, fog, and image space from the cell |
| `0x80` and `0x100` | The full outdoor weather: light, fog, sun, precipitation, and image space |

[Sky modes](../engine/sky-modes.md) gives the full rules. With `0x100`, the game also ignores
any change to the interior cell's own `XCLL` lighting values. On the masters 271 interiors set
`0x80`. Only `LabyrinthianMaze` sets `0x100`, with `0x80`. The game never reads `0x08` (no LOD
water) at run time; two interiors set it.

Record-header flags: `0x20000` Off Limits and `0x80000` Can't Wait. WRLD has the same Can't Wait
bit. With it the player cannot wait or sleep there ([sleep and wait](../engine/sleep-wait.md)).

`XCLC`: one cell is 4096 units wide. Some form-version-43 records have an 8-byte `XCLC`
without the flags word. The high bits of the flags hold Creation Kit noise.

`XOWN` and `XRNK` work as on a REFR ([placed references](placed-references.md)). A
reference in the cell without its own `XOWN` takes the cell's owner. That is why every crate in a
shop is owned ([crime](../engine/crime.md)). In the vanilla install, every owned Whiterun interior has
a 4-byte `XOWN` and none has `XRNK`.

Interior cells are in the CELL top group, in block groups (type 2) and sub-block groups
(type 3). xEdit `UpdateInteriorCellGroup` (in `wbImplementation.pas`) takes the low 24 bits
of the object ID in decimal: the block is the last digit and the sub-block is the digit
before it. For example, object ID 80074 is block 4, sub-block 7. OpenSky looks there first,
then in all other type-2 and type-3 groups, because the labels are only a hint. The FormID
and the `0x01` flag decide what the cell is.

## STAT

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `MODL` | zstring | mesh path under `Data/`; absent for a marker |

The decoder also reads `OBND`, the `MODT` and `MODS` that follow `MODL`, `DNAM` (maximum
angle, `MATO` material, and an SSE snow byte), and `MNAM` (four fixed 260-byte slots, each a
zstring LOD mesh path followed by leftover bytes). The game skips `MNAM` at load and never
reads it; 1,073 `STAT` records have one. Distant objects come from the generated
[LOD files](lod.md) instead. `Skyrim.esm`
has 9,720 STAT records; 9,712 have a model.

Record-header bit 23 (`0x00800000`) means `Is Marker` on `ACTI`, `DOOR`, `FURN`, and `STAT`
(xEdit lines 3306, 4912, 5210, and 10155). The game does not draw a marker, even when it
has a model, such as `XMarkerHeading` with `MarkerXHeading.nif`. In the five vanilla
masters, only these four types set the bit, and every base that sets it is a marker:
spawn points, idle and lean furniture, invisible chairs, map and door markers, and trailer
cameras. A flagged `FURN` is still usable furniture; only its mesh is hidden.

## MSTT, TREE, FLOR, FURN, ACTI, TACT, CONT, DOOR

These placeable base objects share the fields that matter here:

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `FULL` | lstring | name |
| `MODL` | zstring | model path |
| `RNAM` | lstring | ACTI and FLOR: activation text |
| `KSIZ` + `KWDA` | uint32 + FormID array | keywords |
| `KNAM` | FormID | ACTI and FURN: interaction keyword, below |
| `FNAM` | uint8 | DOOR flags; bit 1 means automatic |
| `MNAM` | uint32 | FURN marker flags; bit 25 turns off activation |
| `SNAM` | FormID | sound; meaning depends on the type (below) |
| `ANAM` | FormID | DOOR close sound |
| `BNAM` | FormID | DOOR loop sound |
| `VNAM` | FormID | ACTI activation sound; TACT voice type (`VTYP`) |
| `QNAM` | FormID | CONT close sound (not `ANAM`, unlike DOOR) |
| `VMAD` | struct | scripts |

`KNAM` limits who may use the object. With no `KNAM`, any actor may. With one, only an actor
that has the keyword may use the furniture, or enter or use the activator, such as a trigger
box. An actor has the keyword when its base's, its reference's, or its race's keywords hold it;
magic effect keywords do not count. A projectile has it when its spell's own keywords, or the
keywords of any of the spell's magic effects, hold it. The ammunition and the weapon are not
checked, so an arrow or bolt never has it. In
`Skyrim.esm`, 35 of the 39 `ACTI` keywords are `PlayerKeyword`, so those triggers react only to
the player. 373 `FURN` use `ActorTypeNPC`, and 6 dragon perches use `ActorTypeDragon`. The game
reads `FURN` `KNAM` from form version 37 on. `TACT` and `FLOR` `KNAM` are kept, but nothing reads
them.

- An activator's trigger gives an actor without the keyword nothing at all: no `OnTriggerEnter`
  and no `OnTriggerLeave`.
- A trap counts only contacts from an actor with the keyword, by its base and its race. Without
  it no trap contact is recorded, so no `OnTrapHitStart` or `OnTrapHit` is sent.
- A projectile's hit event on an overlapped trigger, projectile-zone, or gas-trap object needs the
  keyword. When the check fails, only the event is dropped. A solid activator that a projectile
  really hits goes through the normal impact step, which does not read `KNAM`.
- The AI's furniture searches skip furniture whose keyword the actor lacks. When the player's
  follower command points the follower at it, the follower says `REFU` to the player, and command
  mode goes on ([follower commands](../engine/follower-commands.md)). A package or a Papyrus
  `Activate` gives no line. The player's activation does nothing, with no message.

OpenSky applies all of these rules. A projectile that is not a cone sends no hit event to an
overlapped trigger at all, so only a cone's hit event is checked.

ACTI record-header bit 20 means `Ignore Object Interaction`. With it, the FURN bit 25, or
DOOR automatic, the player cannot use the object directly. xEdit lines: ACTI 3297-3332, CONT
4492-4521, DOOR 4908-4933, FURN 5205-5260, MSTT 5409-5437, TREE 10221-10253. CONT contents
are on [item records](item-records.md).

Sound fields by meaning:

| meaning | DOOR | ACTI | CONT |
| --- | --- | --- | --- |
| activation (once, on use) | `SNAM` | `VNAM` | `SNAM` |
| close (once) | `ANAM` | none | `QNAM` |
| loop (continuous) | `BNAM` | `SNAM` | none |

TACT uses `SNAM` as its loop sound, like ACTI.

A sound FormID can name an `SNDR`, or a legacy `SOUN` whose `SDSC` points to an `SNDR`. In
`Skyrim.esm`, all 497 of these links name an `SNDR` directly. Bases with each slot: DOOR
open 92, close 86, loop 0; ACTI activation 33, loop 18; CONT open 135, close 133.

## Flora, trees, and talking activators

xEdit lines (commit `9fb0168`): TACT 3243, TREE 10152, FLOR 10186.

FLOR and TREE carry what a harvest gives:

| field | type | meaning |
| --- | --- | --- |
| `PFIG` | FormID | the item a harvest gives: an `INGR`, `ALCH`, `MISC`, or `LVLI` |
| `SNAM` | FormID | harvest sound (`SNDR`) |
| `PFPC` | 4 x uint8 | percent chance in spring, summer, fall, and winter |

A FLOR reference offers the Harvest action, like a tree. A TACT reference offers Talk. Its use
key raises the talk event with the reference as speaker and the TACT `VNAM` voice type.
The dialogue runtime decides what happens next.

The five masters carry 108 FLOR and 30 TACT records, and all decode. Every TACT has a voice
type; for example `TG05TalkingRock01` names `VTYP` `0001B080`. Across FLOR and TREE, 178
produce links are set: 112 INGR, 34 MISC, 25 ALCH, and 7 LVLI. All of them resolve to a record
OpenSky decodes. `FloraSwampFungalPod01` gives `SwampFungalPod01`, and the tree stump
`TreePineForestStump02AMoraTapinella` gives `MoraTapinellaBits`.

## Workbench data

FURN `WBDT` holds the bench type and skill of a crafting station ([recipes](recipes.md#workbench-data)).

## CELL extras

Source: xEdit `dev-4.1.6` (commit `9fb0168`), `wbRecord(CELL, ...)`.

| Field | Type | Meaning |
| --- | --- | --- |
| `XCIM` | FormID | `IMGS` image space |
| `XILL` | FormID | Interior only. Lock list: a `FLST` of actor bases, or one `NPC_`, that may pass the cell's locks |
| `XCCM` | FormID | Interior only. `REGN` whose weather the interior shows |
| `XNAM` | zstring | Water noise texture |
| `XWEM` | zstring | Water cube map for reflections |
| `XWCN`, `XWCS` | uint32 | Water velocity count |
| `XWCU` | 16 bytes each | Water velocity: a vector and one unnamed float |
| `MHDT` | 1028 bytes | Exterior only. Max height data: a float offset, then 32 x 32 uint8 heights, x-major (below) |
| `TVDT` | bytes | Exterior only. Visibility bit set over cells; skipped for an interior |
| `LNAM` | bytes | Leftover flags that now live in `XCLC` |

## WRLD extras

| Field | Type | Meaning |
| --- | --- | --- |
| `RNAM` | struct | Large references of one cell: int16 Y, int16 X, uint32 count, then per reference a `REFR` FormID, int16 Y, int16 X; repeated |
| `MHDT` | bytes | Max height data: int16 min X, min Y, max X, max Y, then 4 uint8 heights per cell |
| `WCTR` | 2 int16 | Fixed centre cell, used only with `DATA` flag 0x40 |
| `LTMP` | FormID | `LGTM`: exterior cells use interior-style lighting and image space |
| `XLCN` | FormID | `LCTN` |
| `NAM3`, `NAM4` | FormID, float | LOD water and its height |
| `ICON` | zstring | Map image; skipped at load |
| `MODL` | model group | World map cloud model; see below |
| `MNAM` | 28 bytes | Map: usable size (2 int32), NW cell and SE cell (2 int16 each), camera min height, max height, initial pitch |
| `ONAM` | 16 bytes | Map offset: scale, then X, Y, Z offset |
| `NAMA` | float | Distant LOD multiplier on the block-level split distances |
| `NAM0`, `NAM9` | 2 floats | Bounds min and max, in game units; the union over all plugins |
| `NNAM` | zstring | Canopy shadow; read at load, never used |
| `TNAM`, `UNAM` | zstring | HD LOD diffuse and normal textures; skipped at load |
| `OFST` | bytes | One uint32 offset per cell; kept per plugin |

A child worldspace that sets the `PNAM` "use map data" bit (0x04) shows its parent's map
data, not its own.

## How the game uses the cell extras

- `TVDT` is a visibility bit set over the nodes of the world's distant LOD tree. It hides
  distant terrain, object, tree, and water blocks, never cells or references
  ([distant LOD](../engine/distant-lod.md#visibility-data)).
- `XILL` is the cell's lock list: an `NPC_`, or a `FLST` of them. It locks the cell's doors
  and containers when they load, and again when the last listed actor leaves
  ([locks](../engine/locks.md#cell-lock-lists)).
- `XCCM` names the region whose weather an interior with a sky shows
  ([sky modes](../engine/sky-modes.md#the-weather-of-an-interior-with-a-sky)).
- `XWEM` is the cube map water reflects with the game's cube map reflection option on. Interior
  water without one uses `sDefaultCubeMap`, and a worldspace `XWEM` serves its exterior water
  ([water](../rendering/water.md#which-cube-map)).
- `CELL` `MHDT` is the highest point of each 128 by 128 unit square of the cell, so a flying
  dragon can test its landing path against it ([dragon landing](../engine/dragon-landing.md#clearance-test)).
  Height = the float offset + byte * 128, with the byte unsigned. The bytes are x-major: the
  first 32 are the westmost column of squares, south to north. For a point (x, y) in cell
  (cellX, cellY), xSquare = `floor((trunc(x) - cellX * 4096) / 128)` from the west edge,
  ySquare the same from the south edge, and the byte is number `xSquare * 32 + ySquare` after
  the offset. A coordinate outside 0 to 4095 of the cell is not in this grid and falls through
  to the worldspace's coarse grid. Example: the Helgen tower perch (16643, -81299) is in cell
  (4, -20), byte `2 * 32 + 4`, which holds 9,344. The tower top holds 9,728 in xSquare 4,
  ySquares 0 to 2, and xSquare 5, ySquare 0: 253 to 508 units east and 238 to 621 units south
  of the perch. The keep around holds 9,216 to 9,472 and the nearby ground about 8,320 to
  8,704.

## How the game uses the worldspace extras

`MHDT` is read the first time it is needed, from the last plugin that has it; a later
override without `MHDT` does not clear it. For Tamriel, `Skyrim.esm` has none, and the grid
comes from `Update.esm` and the plugins after it. After the four int16 bounds (min X, min Y,
max X, max Y), each cell has 4 bytes, one per 2048-unit quarter of the cell:

- cell X = `floor(x / 4096)`, a true floor, so -1000 is in cell -1; the same for Y;
- cell index = `(cellX - minX) * (maxY - minY + 1) + (cellY - minY)`, X-major, with the cell's
  bytes at offset `8 + 4 * index`;
- quarter q = the whole part of `(abs(c) mod 4096) / 2048`, then `1 - q` for a coordinate
  below 0. So -2048.0 is in the west quarter, and -4096.0, in cell -1, in the east quarter;
- byte in the cell = quarter X + 2 * quarter Y: 0 south-west, 1 south-east, 2 north-west, 3
  north-east;
- height = `byte * 256 - 16384` game units.

A point outside the bounds gets no height of its own; a dragon's landing test then repeats the
last height read in the same test. When a worldspace has no coarse grid at all, such a sample
adds nothing. Example in Tamriel, bounds (-57, -43, 62, 51): (-30000, -76000) is
cell (-8, -19), index 4679, bytes 71, 78, 73, 86. Quarter X is 1 (east), quarter Y is 0 (south),
so byte 1 = 78, and the height is `78 * 256 - 16384 = 3584`.

The world map uses this height. A flying dragon's landing test uses it for any point whose
cell is not held in memory with its own `CELL` `MHDT`; `LAND` heights are never read there.

`NAM0` and `NAM9` are joined over all plugins: the minimum of every `NAM0` and the maximum
of every `NAM9`. Each plugin's own pair is kept too. The midpoint of the union is the pivot of
the `ONAM` map transform below. With `DATA` flag 0x40 the pivot is `WCTR * 4096 + 2048` on each
axis instead. When a quest fills its aliases, a search of reference lists runs cell by cell from
`floor(NAM0 / 4096)` up to, but not including, `floor(NAM9 / 4096)`. Nothing else reads them.

`ONAM` moves a world position `p` to the map: `p' = (p - c) * scale + c + offset`, where
`c` is that pivot with Z set to 0. The defaults are scale 1 and offsets 0. With scale 1 or
0, only the offset applies. A negative scale mirrors the points. The map menu uses it for the
player marker and for markers in child worlds, and the move into an interior stores the
player's last outdoor position through it. Examples: Blackreach 2.5, Sovngarde -1, and cave
worlds 0.0001 with an offset, so every point falls on one spot.

`NAMA` multiplies the squared `fBlockLevel0Distance` and `fBlockLevel1Distance` thresholds
that split the distant LOD levels.

`WCTR` counts only when `DATA` flag 0x40 is set. It then forces the centre of the loaded
grid, which stays there as the player walks. A position is inside the world when
`|floor(x / 4096) - WCTR x| <= h` and the same holds for y, where `h` is the loaded grid size
shifted right by one: 2 for a grid of 5. Without 0x40 every position is inside. Nothing pushes a
walking player back into the area; a player who walks out just leaves the loaded cells. 23
worldspaces have `WCTR`.

A queued player move to a world and a position that arrives outside the area sets x and y to
`WCTR * 4096`, the south-west corner of the centre cell, and keeps z. These moves are load-door
travel, `coc` to an exterior cell, fast travel, and world map travel. A move made straight to a
reference is not checked, and neither is an interior.

A save loaded outside the area, or one whose saved cell is missing or cannot load, sends the
player to a fallback spot. For a position the check runs only in a world with `DATA` flag 0x04,
while border regions are switched on (the default), and only for a position inside one of the
world's border regions. No vanilla world has flag 0x04, so a vanilla save never fails it; a save
in a 0x40 world only resets the grid centre. The fallback spot is the reference
`RiverwoodInnCenterMarker` (`Skyrim.esm` 01DC0A). Without it, the game uses `Tamriel` cell 0, 0
and places the player as `coc` does: the south-west corner + 2048 on both axes at land height,
then the first `COCMarkerHeading`, `XMarkerHeading`, `XMarker`, or door arrival point in the
cell, with z raised to land height. Without `Tamriel` nothing happens.

`MODL` is the world map's cloud model ([world map](../engine/world-map.md#map-clouds)).

`CNAM` is the climate. `LTMP` puts the world's exterior cells in the sky dome mode, lit by the
template ([sky modes](../engine/sky-modes.md#a-worldspace-with-interior-lighting)). `RNAM`
fills the large-reference table, which is updated as cells attach. `OFST` is kept per
plugin.

## Activator, door, furniture, flora, tree, and movable static details

Source: xEdit `dev-4.1.6` (commit `9fb0168`), `wbRecord(ACTI, ...)` and the records named below.

| Record | Field | Type | Meaning |
| --- | --- | --- | --- |
| all | `OBND` | 12 bytes | Object bounds |
| all | `MODL`, `MODT`, `MODS` | model group | See [records](records.md) |
| all | `DEST` group | destruction | See [records](records.md) |
| `ACTI`, `FURN`, `FLOR` | `PNAM` | 4 bytes | Marker color, RGBA |
| `TACT` | `PNAM` | 4 bytes | Unnamed by xEdit; read like the marker color |
| `ACTI`, `FURN`, `FLOR`, `TACT` | `FNAM` | uint16 | Flags |
| `ACTI` | `WNAM` | FormID | Water type `WATR` |
| `DOOR` | `TNAM` | FormID | Random teleport destination, a `CELL` or `WRLD`; repeated |
| `FURN` | `NAM1` | FormID | Associated spell |
| `FURN` | `ENAM`, `NAM0`, `FNMK` | uint32, 4 bytes, FormID | One marker: index, disabled entry points (2 unknown bytes, then uint16 flags), keyword |
| `FURN` | `FNPR` | 2 uint16 | Marker entry: type (0 none, 1 sit, 2 lay, 4 lean), entry point flags |
| `FURN` | `XMRK` | zstring | Marker model. The game skips it at load |
| `TREE` | `CNAM` | 12 floats | Trunk and branch flexibility, trunk, front, back, and side amplitude, front, back, and side frequency, leaf flexibility, amplitude, and frequency |
| `MSTT` | `DATA` | uint8 | Flags: 0x01 on local map, 0x02 unknown, 0x04 static. With 0x04 the movable static counts like a static for large-reference status: bound radius × scale above `fLargeRefMinSize` (512). Without it, it is never a large reference. No reader of 0x01 or 0x02 is known |
| `MSTT` | `SNAM` | FormID | Looping sound |

Entry point flags: 0x01 front, 0x02 behind, 0x04 right, 0x08 left, 0x10 up.
