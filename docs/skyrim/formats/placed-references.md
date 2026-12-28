---
type: File Format
title: Placed references (REFR, XLKR, XPRM)
description: REFR layout, teleport and ownership fields, linked references, and primitive volumes,
  with what Skyrim.esm contains.
tags: [format, plugin, records, reference, trigger]
---

# Placed references

A REFR places one base object in a cell. Placed actors (ACHR) have the same shape; see
[actor records](actors.md). The base objects are on
[world records](world-records.md). Shared decode rules are on
[record decoders](records.md).

Sources: UESP [`/REFR`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/REFR) and xEdit
`dev-4.1.6` `Core/wbDefinitionsTES5.pas`.

## REFR fields

| field | type | meaning |
| --- | --- | --- |
| `NAME` | FormID | base object; required |
| `DATA` | float32[6] | position, then rotation in radians; required |
| `XSCL` | float32 | scale; absent means 1.0 |
| `XTEL` | 32 bytes | teleport destination |
| `XRDS` | float32 | light radius |
| `XEMI` | FormID | emittance (`LIGH` or `REGN`) |
| `XLKR` | 4 or 8 bytes | linked reference; repeated |
| `XPRM` | 32 bytes | primitive volume |
| `XOWN` | FormID | owner, an NPC_ or FACT |
| `XRNK` | int32 | faction rank needed to use it freely |
| `XCNT` | int32 | stack size of a placed item; absent means 1 |
| `VMAD` | struct | scripts ([VMAD](vmad.md)) |

`XTEL` is always 32 bytes: destination door REFR FormID, position float32[3], rotation
float32[3] in radians, and uint32 flags (`0x01` no alarm). Any other size is malformed. The
game keeps only the low byte of the flags, and nothing reads `0x01`.

`XOWN` is a 4-byte FormID in Skyrim. xEdit's
[`wbOwnership`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas)
uses a 12-byte form only from Fallout 4 on. A null `XOWN` means not owned. `XRNK` matters
only when the owner is a faction. In `Skyrim.esm`, 7,765 references have `XOWN` and 118 have
`XCNT`.

The record flag `0x2000` on an `XMarkerHeading` is xEdit's "Sky Marker": a point in the air for a
flyer ([package flight](../world/dragon-package-flight.md#in-the-air)).

## Rotation

The three `DATA` angles are Euler angles in radians, M = Rx·Ry·Rz. An actor (`ACHR`) is
different: the game draws it with its heading Z only, plus its own ground tilt, and ignores
the placed X and Y ([actor tilt](../actors/actor-tilt.md#the-stored-angles-of-an-actor)).

## XLKR: linked references

`XLKR` is the link that Papyrus `ObjectReference.GetLinkedRef(akKeyword)` follows. It
repeats: one field per link.

| bytes | layout |
| --- | --- |
| 8 | FormID keyword (0 or `KYWD`), FormID linked reference |
| 4 | FormID linked reference, no keyword |

A null keyword means the same as the 4-byte form. `GetLinkedRef` with a keyword matches only
that keyword; without one it matches only a link with no keyword.

UESP's REFR page says: "8-byte struct: formid 0 or KYWD ..., formid REFR ...; 10 instances
of 4 byte struct with just a formid in Skyrim.esm". xEdit line 9910 declares
`wbRArray('Linked References', wbStruct(XLKR, 'Linked Reference', [wbFormIDCk('Keyword/Ref',
...), wbFormIDCk('Ref', ...)], cpNormal, False, nil, 1))`. The last `1` is
`aOptionalFromElement` (`Core/wbInterface.pas` line 4345), which makes the second FormID
optional and the 4-byte form valid.

In `Skyrim.esm`: 12,477 `XLKR` on 11,287 of 693,333 REFRs. 12,467 are 8 bytes and 10 are 4
bytes, as UESP says. 10,244 of the 8-byte ones have a null keyword. All 56 different
keywords are `KYWD` records, and the second FormID is never a keyword, which confirms the
order. No reference repeats a keyword or has two links without one. The most links on one
reference is 19.

Uncertain: xEdit allows `PLYR`, `ACHR`, or `REFR` in the first slot, because in the 4-byte
form that slot is the reference. `Skyrim.esm` never puts a reference in the first slot of an
8-byte form.

## XPRM: primitive volume

`XPRM` is an invisible volume: trigger boxes, activation volumes, portal boxes, and
occlusion volumes. A reference has at most one.

| offset | type | meaning |
| --- | --- | --- |
| 0 | float32[3] | half size on each axis, before `XSCL` |
| 12 | float32[3] | Creation Kit wireframe color, 0 to 1 |
| 24 | float32 | unknown; xEdit calls it "Alpha" |
| 28 | uint32 | shape: 0 none, 1 box, 2 sphere, 3 portal box, 4 line |

The size is half the size: UESP says "Bounds / 2" and xEdit shows it with a scale of 2. For a
sphere, the three values are radii. Any size other than 32 bytes, or a shape above 4, is
malformed, because a guessed volume would have the wrong size or shape.

For a reference whose base is an acoustic space (`ASPC`), the game always builds a box, whatever
the shape value says. It also resets that reference's scale to 1, so `XSCL` does not grow the box
([acoustic space](acoustic-space.md#placed-acoustic-spaces)).

UESP's REFR page says: "32 byte struct: float[3] - x,y,z Bounds / 2; float[3] - r,g,b Color
/ 255; float - unknown: 0.15, 0.2, 0.25, 1.0 seen, same for any given base object; uint32 -
unknown: 1-4 seen, 1 Box, 2 Sphere, 3 Portal Box, 4 Unknown". xEdit line 9701 declares
`wbStruct(XPRM, 'Primitive', [wbStruct('Bounds', [wbFloat('X', cpNormal, True, 2, 4), ...]),
wbFloatRGBA, wbInteger('Type', itU32, wbEnum(['None', 'Box', 'Sphere', 'Portal Box',
'Line']))])`. `wbFloatRGBA` is red, green, blue, alpha (`Core/wbDefinitionsCommon.pas`
line 6484).

In `Skyrim.esm`: 13,668 `XPRM` on 13,668 REFRs, all 32 bytes. Shapes: box 10,163, sphere
137, portal box 3,135, line 233, and never 0. 129 axes are exactly zero, and the largest
half size is 18,027.004. Every color value is in 0 to 1, so UESP's "Color / 255" is only how
the Creation Kit shows it. The unknown float has exactly four values, 0.15, 0.2, 0.25, and
1.0, as UESP says. This confirms the field order.

Uncertain: the four values of the unknown float look like an editor drawing hint, not
something the game uses. How a line volume uses three sizes is also not known.

## Rooms and portals

Interiors mark their rooms and the doorways between them with references to two `STAT`
bases. Source: xEdit `dev-4.1.6` `wbRefRecord(REFR, ...)` (`XRMR`, `XLRM`, `XPOD`).

| reference | base | `XPRM` | own fields |
| --- | --- | --- | --- |
| room marker | `RoomMarker` | box | optional `XRMR` (uint16 header, a main room byte, an unused byte), optional `LNAM` lighting template and `INAM` image space, one `XLRM` FormID per linked room |
| portal | `PortalMarker` | portal box | `XPOD`: origin room, then destination room, two FormIDs |

In `Skyrim.esm`:

- 1,991 references carry `XRMR`, none deleted. Every one is a `RoomMarker` with a box
  primitive. 618 have `LNAM` and 86 have `INAM`, naming 52 lighting templates and 18 image
  spaces.
- The main room byte is 1 on 667 markers and 0 on 1,324. 1,606 markers have links: 644 main
  rooms and 962 secondary rooms.
- 3,561 references have the base `RoomMarker`, and 1,570 of them have no `XRMR`. Over all masters it
  is 1,884 of 4,405.
- Over all masters, 553 references carry `XMBR`: 496 name a room marker and 57 another marker.
- 2,486 references carry `XPOD`. Every one is a `PortalMarker` with a portal box, and each
  holds exactly one pair. 15 pairs have a null end.
- A portal box is thin on its local Y axis (half size 1), so it is a doorway-sized plate.
- Room boxes are often turned about Z, so a room is an oriented box, not an axis-aligned one.

What the camera sees through them is on the [room visibility](../rendering/room-visibility.md)
page.

## Locks, enable parents, and map markers

Source: xEdit `dev-4.1.6` (commit `9fb0168`), `wbRefRecord(REFR, ...)`, `wbXLOC`, `wbXESP`, and
`wbMapMarkerEnum`.

`XLOC` is 20 bytes on every one of the 1,505 vanilla locks: uint8 level, 3 unused bytes, a `KEYM`
FormID, uint8 flags (0x01 locked, 0x04 leveled) and 3 unused bytes, a uint32 broken-lock counter,
and a uint32 of unknown use. Levels are 1 novice, 25 apprentice, 50 adept, 75 expert, 100 master,
and 255 requires key. The game bands any value by its `iLockLevelMax*` settings, and 310 vanilla
locks store 0, which reads as Novice ([locks](../world/locks.md#levels)). At load the game sets flag
0x01 on every reference with `XLOC`, whatever the file says
([locks](../world/locks.md#broken-locks)). Nothing reads flag 0x08.

`XESP` is a parent reference and uint8 flags (0x01 opposite of parent, 0x02 pop in), then
3 unused bytes. `REFR`, `ACHR`, and `PHZD` carry it.

A map marker is an empty `XMRK` followed by `FNAM` (uint8 flags: 0x01 visible, 0x02 can
travel to, 0x04 hidden from show-all), `FULL` (the marker name), and `TNAM` (uint8 marker
type, then 1 unused byte). The marker type names follow xEdit's `wbMapMarkerEnum`.

## PHZD and PGRE

Placed hazards and projectiles share the reference layout above. A `PGRE` is a live projectile
that gets no launch speed and never expires, and a `PHZD` has no time limit. See
[hazards](hazards.md#phzd-and-pgre).

## Other REFR and ACHR fields

Source: xEdit `dev-4.1.6` (commit `9fb0168`), `wbRefRecord(REFR, ...)`, `wbRefRecord(ACHR, ...)`,
`wbRagdoll`, `wbActionFlag`, `wbXLOD`, and `wbSizePosRot`. The next section says what the game does
with them.

| Field | Type | Meaning |
| --- | --- | --- |
| `XMBO` | 3 floats | Bound half extents; never read |
| `XOCP` | 9 floats | Occlusion plane: width, height, position, rotation quaternion; dropped at load |
| `XPOD` | FormID pairs | Portals: origin and destination `REFR` |
| `XRMR` | 4 bytes | Room bound header: uint16 (low 14 bits linked room count, 0x8000 `LNAM` follows, 0x4000 `INAM` follows), a stored byte, 1 more byte |
| `LNAM`, `INAM` | FormID | Room lighting template and image space |
| `XLRM` | FormID | A linked room; repeated |
| `XMBP` | 0 bytes | Multibound primitive marker; skipped at load |
| `XRGD` | 28 bytes each | Ragdoll body pose: uint8 part number, 3 unused bytes, position, rotation |
| `XRGB` | 3 floats | Ragdoll biped rotation |
| `XPWR` | FormID, uint32 | Water that reflects (0x01) or refracts (0x02) this reference; repeated |
| `XLTW` | FormID | A water this light lights; repeated |
| `XLIG` | 16 or 20 bytes | Light data: FOV offset, fade offset, end distance cap, shadow depth bias, optional uint32 the game drops |
| `XALP` | 2 bytes | Alpha cutoff, then a base byte the game never reads |
| `XWCN`, `XWCS`, `XWCU` | as in `CELL` | Water current velocities |
| `XCVL`, `XCVR` | 3 floats | Water current linear and rotational velocity |
| `XCZR` or `XCZC`, `XCZA` | FormID, bytes | Water current reference or cell, then unknown data. The game skips all three at load; `XCZA` is not an `XWCU` float |
| `XAPD` | uint8 | Parent activate only |
| `XAPR` | FormID, float | Activate parent and delay; repeated |
| `XLCM` | int32 | Level modifier: 0 easy, 1 medium, 2 hard, 3 very hard |
| `XTRI` | uint32 | Collision layer index |
| `XNDP` | FormID, int16, 2 bytes | Navmesh door link: navmesh and triangle |
| `XLRT` | FormID array | Location reference types |
| `XIS2`, `XIBS` | 0 bytes | Ignored by sandbox; `XIS2` is stored and never read, `XIBS` is skipped |
| `XCHG` | float | Charge |
| `XACT` | uint32 | Action flags: 0x01 use default, 0x02 activate, 0x04 open, 0x08 open by default; low byte kept |
| `XHTW`, `XFVC`, `XHLP` | float | Head-tracking weight, favor cost, health |
| `ONAM` | 0 bytes | Open by default |
| `XLOD` | 3 floats | Distant LOD data, unnamed by xEdit |
| `XCLP` | 8 bytes | Linked reference start and end colors |
| `XTNM`, `XMBR`, `XSPC`, `XLIB`, `XLCN`, `XEZN`, `XLRL`, `XATR`, `XHOR`, `XMRC`, `XRTM` | FormID | Teleport message, multibound, spawn container, leveled item base, persist location, encounter zone, location reference, attach reference, horse, merchant container, random door teleport marker |

A patrol stop opens with `XPRD` (idle time). `XPPA`, `INAM` (an `IDLE`), `PDTO` topics,
and on `ACHR` `TNAM` (a `DIAL`) belong to the last stop. So `INAM` is a patrol idle after
`XPRD` and a room image space before it. `PDTO` is a uint32 type, then a `DIAL` (type 0)
or a 4-character subtype. `SCHR`, `SCTX`, `SCDA`, `QNAM`, and `SCRO` are leftovers of an
older script format; xEdit marks them unused.

`ACHR` also carries `XLKR`, `XOWN`, `XRNK`, `XCNT`, `XRDS`, and `XEMI`.

`XLCN` is the location the editor stored on a `REFR` or `ACHR`. 5,900 of the 12,955 placed actors
have it. The game reads it with the record and never updates it when the reference moves, so it is
not the last location the reference was in. It is not written because a reference is persistent, is
in a quest alias, or was made by `PlaceAtMe`. A copy of the reference's extra data copies it. One
other case writes it: an alias fill that finds a candidate in a location's list while the candidate
is not in memory makes a stand-in, and the stand-in gets that location. Where the field counts is on
[alias fills](../quests/alias-fills.md#location-of-a-reference-alias).

For a reference that is not an actor, the game also keeps the start position, rotation, and
location, once, when the reference is first moved. A question about the editor location uses that
value.

## How the game uses the reference extras

`XLIG` changes the light the reference places:

- FOV offset: a spotlight's shadow field of view is `(base FOV + offset) * pi / 180`
  radians. A hemisphere shadow light uses pi, and an omnidirectional one 2 pi. The sum picks the
  kind of shadow view, so a spotlight that reaches pi casts as a hemisphere and one that reaches
  2 pi as an omni light ([point light shadows](../rendering/shadows.md#point-light-shadows)).
- Fade offset: the light's dimmer is the base fade plus the offset, and the flicker
  amplitude scales with it. A runtime flag can skip it.
- End distance cap: no effect.
- Shadow depth bias: scaled, then subtracted in the shadow light's [depth
  compare](../rendering/shadows.md#the-depth-bias). The default is 1.0.
- The fifth uint32 is dropped at load.

`XALP` sets the alpha-test threshold to the cutoff byte on each shape of the model whose
alpha flags have bit 0x8000 set.

`XACT` keeps its low byte, with a default of 1. Bit 0x08 turns the open and close sense
round, and bit 0x04 is cleared. Activating some references toggles 0x08. In `Skyrim.esm`
all 354 `XACT` fields hold 0x0D and sit next to an `ONAM`, so the reference rests open.

`XRMR` starts with a uint16. Its low 14 bits are the linked room count. Bit 0x8000 means an
`LNAM` follows, and bit 0x4000 means an `INAM` follows; both are read by position. The fourth
byte is not used. The [room lighting](#room-lighting) section below gives the rest.

`XTRI` is the Havok collision layer of a primitive's shape. Without it, the layer is 22 or 3,
and layer 23 is handled on its own.

`XRGB` applies only to actors, and only after an `XRGD` with at least one bone. When the 3D
of a dead actor loads and the three floats are not all 0, they become the local rotation of
the first child of the actor's 3D root. They are Euler angles in radians, M = Rx·Ry·Rz, with
the same convention as a reference's rotation. The `XRGD` bone pose is applied after it. When
the game saves a ragdoll pose, it writes that node's rotation back as the same three angles.
Example: (0, 0, 1.5708) turns the node 90 degrees about Z.

`XRGD` is the pose of each rigid body of the reference's 3D:

- The entry count is the field size over 28, kept in one byte. A size that is not a whole number
  of entries counts as no entry.
- Entries go to bodies in order: a depth-first walk of the whole loaded 3D, a node before its
  children, in child order. Each node with a collision object that holds a rigid body takes one
  entry, also on an attached model such as a weapon. A fade node with its own collision ends the
  walk below it: it is not posed and its children are not visited.
- The first byte is not an index. It must equal the part number of that body's collision filter
  (bits 8 to 12 of the NIF Havok filter), and serves only as a check. The vanilla humanoid order
  is 2, 8, 9, 10, 14, 15, 16, 2, 3, 4, 0, 1, 11, 12, 13, 5, 6, 7. Creatures often have all zeros.
- The position is the node's local translation, relative to its parent node. The rotation is its
  local rotation as Euler angles in radians, converted as for `XRGB`. Example: a spine body with
  position (0.03, 0.04, 31.3).

The pose applies at the end of the 3D load of a dead actor, or one knocked down or in ragdoll. A
living standing actor ignores it. `XRGB` goes first. Each matched node then takes the entry's
translation and rotation, its body moves to the node, and the body becomes dynamic. So the corpse
starts in that pose and simulates from it: a pose that floats falls. A body after the last entry
keeps the skeleton pose. A part number that does not match, or fewer bodies than entries, stops
the pose there: posed bodies keep it, and the whole 3D becomes dynamic. A dead actor with `XRGD`
skips the set-up a corpse without a stored pose gets at load.

For an actor in ragdoll, the reference's position is the place of the root body, and its Z angle is
that body's heading ([where a ragdoll is](../physics/ragdoll.md#where-a-ragdoll-is)). `XRGB` holds
the rest of the tilt. The game keeps the same kind of pose in memory when it releases and loads the
3D of a fallen actor during play.

`XNDP` is bookkeeping between a door and its navmesh. It changes nothing else.

`XFVC` is the extra favour cost of a crime. It counts when the player commits a crime of type
0 to 6 (6 is a werewolf transformation) and a unique NPC judges it. Membership in a faction
that ignores that crime type lets the crime pass first. Pickpocketing, and an assault on that
NPC, never take the favour test. The test:

1. cost = crime value + truncate(`XFVC` of the target reference); a werewolf transformation
   counts as 1000;
2. cost = truncate(cost * m), at least 1, where
   `m = fSpeechcraftFavorMax + (fSpeechcraftFavorMin - fSpeechcraftFavorMax) * Speech / 100`;
3. points = truncate(cost * `fCrimeFavorMult` + `iCrimeFavorBaseValue`);
4. the NPC ignores the crime when the points are at most its relationship rank with the player
   (4 lover down to -4 archnemesis).

Example: cost 1 at Speech 100 gives 0.5, which becomes 1. A friend (rank 1) ignores the crime;
an acquaintance (rank 0) does not. `INFO` favour levels 1, 2, and 3 read the globals
`FavorCostSmall`, `FavorCostMedium`, and `FavorCostLarge` with the same Speech multiplier.

`XHTW` is stored and never read. When it loads, the value also lands in the favour cost
slot, which a later `XFVC` overwrites. `XMBO` and `XIS2` are stored and never read. `XOCP`,
`XIBS`, and `XMBP` are dropped at load.

## Attached references

`XATR` names the reference this one hangs from, its attach parent. In the masters only
`Dawnguard.esm` and `Dragonborn.esm` use it. The game attaches the child when the child's model
finishes loading while the parent's model is loaded, and again for each attached child when the
parent's model loads:

1. It searches the parent's model, depth first, for the first node named by
   `sRefAttachNodeName`, `REF_ATTACH_NODE`. Without one, nothing happens.
2. The child's model becomes a child of that node, with:
   - local rotation = inverse of the node's world rotation x the reference's own rotation;
   - local scale = |reference scale / node world scale|;
   - local position = inverse node rotation x (reference position - node world position) /
     node world scale.

So the child keeps its placed world position as of the moment it attaches, and then moves with
the node. When the node's rotation is close to singular (determinant at most 0.000001), the
inverse is not divided by the determinant.

- When the parent's model is removed, because it unloads, is disabled, or is deleted, the
  child's model goes with it.
- When the parent's model is swapped, the child returns to its own placement, then attaches
  again to the new model.
- The child's collision becomes keyframed and follows the node.

In the masters the parents are Dawnguard's rowing boat (`ShipRowBoatAnim01`, whose attach node
plays a looping sequence) and Soul Cairn rocks, and Dragonborn's 96 Dwemer bridge pieces on
`DLC2dunFahlbtharzRotateHelper` activators, which turn their attach node through their
sequences.

## Room lighting

The third `XRMR` byte marks the main room of a linked group:

- A room with no `XLRM` links, or with links and the byte set to 1, is its own room.
- A room with links and the byte 0 is a secondary room. The game first checks all its direct links.
  The first one with the byte set, or with no links, is the main room. If there is none, it searches
  each link in turn the same way, skipping rooms already seen. The secondary room's box becomes an
  extra box of the main room, and a portal end that names it is redirected to the main room.
- A secondary room's `LNAM` goes to a main room that has none. Its `INAM` is ignored.
  In `Skyrim.esm`, 24 main rooms take an `LNAM` this way, and 11 secondary `INAM` are ignored.

A room box is axis-aligned when every rotation angle of its marker is below 0.01 radians,
and oriented otherwise.

In an interior, each frame the game tests one point: the camera position moved forward by the
near-plane distance. The current room is the room that holds the point:

- last frame's room, while it still holds the point;
- else the first room in the cell's list that holds it;
- else no room.

The current room's `LNAM` replaces the cell lighting completely: `XCLL` and its `LTMP`
inherit flags are not read. Without `LNAM`, or with no room, the cell lighting applies.
The room's `INAM` image space replaces the cell's `XCIM`; without it the cell's image space
applies, else the default one.

When the current room changes, the old room's values blend into the new room's over
`fRoomLightingTransitionDuration` (3.0 seconds). With t = elapsed seconds / duration,
clamped to 0 to 1, the factor is t·t·(3 − 2t). The blend covers the image space and every
lighting value: ambient, directional, the fog colours, distances, power, and max, and the
directional ambient colours and specular. A new room change waits until the running blend
ends. Example: ambient red 0.20 in room A and 0.60 in room B gives 0.2625 after 0.75 s, 0.40
after 1.5 s, and 0.60 after 3 s.

## Map marker index

On the five masters the persistent references hold 436 map markers.
