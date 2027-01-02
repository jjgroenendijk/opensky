---
type: Save Format
title: OpenSky native save container (.osav)
description: Byte layout of OpenSky's own .osav save file — header, load-order fingerprint,
  chunk stream, reference deltas — and its determinism, version, and error rules.
tags: [format, save, io, world-state, determinism]
---

# OpenSky native save container

`.osav` is the file OpenSky writes when it saves a session. It holds the
[world-state snapshot](../saves/runtime-state.md) (every runtime change to what the plugins
say), the load order of the session, and a small header.

This format is OpenSky's own, not Bethesda's `.ess`. Nothing in it is reverse engineered, so
this page is the specification. A `.ess` file is a separate export
([ESS export](../saves/ess-export.md)); it is never a slot in the save store.

All integers are little-endian. Floats are IEEE 754 bit patterns, little-endian. A string is
a `UInt16` byte length followed by that many UTF-8 bytes. The chunk payloads are on
[save chunks: world and scripts](save-world-chunks.md),
[save chunks: player and map](save-player-chunks.md), and
[save chunks: actors](save-actor-chunks.md).

## Design goals

- Same state, same bytes. Everything after the header is a pure function of the snapshot
  and the fingerprint. Two sessions that reach the same state in a different order write the
  same bytes. So a round-trip test is a byte comparison.
- Old and new builds can read each other's files, with one exception. The body is a list of
  tagged chunks with lengths. A build skips a chunk it does not know. But inside `RDLT`, an
  unknown component kind is an error, because a delta that silently lost a component gives a
  world that looks right and is wrong.
- Older OpenSky saves are not a constraint. When the right design changes a saved component,
  the change lands, and its commit says under Impact/Risk that older saves lose that data.

## Header

| offset | type | field | notes |
| --- | --- | --- | --- |
| 0x00 | char[4] | magic | ASCII `OSAV` |
| 0x04 | uint32 | formatVersion | 1; the only version this build reads |
| 0x08 | uint32 | metadataLength | size of the metadata block |
| 0x0C | bytes | metadata | `metadataLength` bytes |

The metadata block holds a uint64 creation time (seconds since the Unix epoch) and a string
with the app version. The caller passes the time in, so a test can write the same bytes
twice. The decoder stops after the app version and skips any bytes left in the block, so a
newer build can add metadata without a version change.

## The deterministic region

Everything after the metadata is deterministic:

- Entries are written sorted in `ReferenceKey` order, never in the order they changed.
- Inside an entry, components are written in ascending tag order. The decoder rejects any
  other order, so a delta has exactly one valid spelling.
- The encoder never reads the clock, a hash seed, or dictionary order.

Two saves of the same state at different times differ only in the header.

## Load-order fingerprint

A uint32 plugin count, then for each plugin in load order:

| type | field | notes |
| --- | --- | --- |
| string | name | file name as on disk |
| uint32 | hedrVersion | bit pattern of the HEDR version float (0.94, 1.7, 1.71) |
| uint32 | recordCount | HEDR record and group count |
| uint32 | nextObjectID | HEDR next object ID |

The three numbers come from the TES4 `HEDR` field ([FormID](../core/formid.md)). The
Creation Kit updates them whenever the file changes, so they are a cheap "same plugin?"
check. The list is the resolved [load order](../core/plugins-txt.md).

A load compares the lists position by position and names the first difference. Case in file
names is ignored. Order matters: a plugin `ReferenceKey` uses the name and survives
reordering, but FormIDs and masters do not. Decoding does not check the fingerprint, so a
tool can read a save on a machine without the game.

## Chunks

The rest of the file is chunks, until the end of the file:

| type | field | notes |
| --- | --- | --- |
| char[4] | tag | four ASCII bytes |
| uint32 | payloadLength | size of the payload |
| bytes | payload | `payloadLength` bytes |

A chunk that runs past the end of the file is an error. A chunk with an unknown tag is
skipped by its length. Each payload is read with its own cursor, so a bad count inside one
chunk cannot read into the next.

| tag | contents | page |
| --- | --- | --- |
| `GALC` | next generated-reference number | below |
| `RDLT` | reference deltas: enable, transform, activation, deletion | below |
| `GVAR` | global variable values | world |
| `CLOK` | game clock | world |
| `PLOC` | the player's cell, position, and facing | world |
| `WTHR` | the weather and its transition | world |
| `PSCR` | Papyrus script instance state | [script](save-script-chunks.md) |
| `PTMR` | pending Papyrus update timers | [script](save-script-chunks.md) |
| `PCAL` | Papyrus calls that were running or waiting | [script](save-script-chunks.md) |
| `PFNC` | the code of the functions that the calls run | [script](save-script-chunks.md) |
| `PTYP` | declared types of script variables | [script](save-script-chunks.md) |
| `PVAR` | objects and arrays in script variables, and scripts of magic effects | [script](save-script-chunks.md) |
| `SCRS` | form changes a script made through natives | world |
| `INVN` | inventories | world |
| `SPWN` | spawned references | world |
| `SPLV` | difficulty of spawned actors | [script](save-script-chunks.md) |
| `QSTS` | quest running, stages, objectives | world |
| `QJLG` | journal log entries | world |
| `QTRK` | quests the journal has shown, and the tracked ones | world |
| `QJRN` | the journal's list of objectives, and the text data of older runs | [script](save-script-chunks.md) |
| `QALS` | filled reference aliases | world |
| `QLOC` | filled location aliases | world |
| `SCNS` | playing scenes | world |
| `SCNP` | paused scenes | world |
| `SCNG` | steps and pause reasons of playing scenes | world |
| `SMQS` | story-manager starts of older saves | world |
| `SMNS` | story-manager starts per node | [script](save-script-chunks.md) |
| `SMST` | story events that wait, and the start-game pass mark | [script](save-script-chunks.md) |
| `PFRG` | quest fragments that wait | [script](save-script-chunks.md) |
| `PQSC` | scripts of quests and aliases | [script](save-script-chunks.md) |
| `PREG` | what scripts registered for | [script](save-script-chunks.md) |
| `PLOG` | the open user logs | [script](save-script-chunks.md) |
| `QSEV` | story events of quests that wait to start up | [script](save-script-chunks.md) |
| `DLBS` | speakers in an exclusive dialogue branch | world |
| `IDLP` | playing idles | world |
| `TRNS` | running `TranslateTo` moves | world |
| `GSEQ` | sequences that scripts play on meshes | world |
| `SOCL` | social timers and marks of actors | world |
| `HELP` | help messages shown per input event | world |
| `PRUL` | god mode and crime-report rules | world |
| `MSTS` | the journal's stats | world |
| `CRST` | pending cell resets | world |
| `VRST` | merchant chest restock times | world |
| `AVAL` | current health, magicka, stamina | actors |
| `AVOV` | actor-value offsets and modifiers | actors |
| `AVDM` | damage an imported Skyrim save left | actors |
| `TILT` | ground tilt of actors | below |
| `DETH` | deaths, corpse positions, and cut heads with where they rest | actors |
| `CBTS` | hostility | actors |
| `DLGS` | dialogue said counts | actors |
| `DLGT` | game days that said lines reset | actors |
| `AEFF` | active magic effects | actors |
| `ECHG` | enchantment charge and worn effects | actors |
| `SPLB` | spellbooks: known spells, read books, readied hands, spent powers | actors |
| `PRKS` | owned perks | actors |
| `PLVL` | player level, experience, perk points, attribute picks | actors |
| `PLGD` | legendary counts per skill | actors |
| `PTRN` | training sessions bought this level | actors |
| `FCTN` | faction memberships | actors |
| `RELS` | scripted relationship ranks | actors |
| `RELF` | the rank each pair first reached as friends | actors |
| `CRIM` | crime gold and crime counts | actors |
| `STOL` | stolen item counts | actors |
| `CRVG` | violent part of crime gold | actors |
| `GDCR` | the crimes each guard chases the player for | world |
| `TMPR` | tempered quality of each copy | actors |
| `ICPY` | every distinct item copy | actors |
| `CPOT` | brewed potions and poisons | actors |
| `INGK` | known ingredient effects | actors |
| `FAVS` | favourites and hotkeys | actors |
| `ENCK` | known and made enchantments | actors |
| `HRVS` | harvested flora and trees | below |
| `HRVD` | game day of each timed harvest | below |
| `LOCK` | changed locks | below |
| `RLOC` | references moved into another cell | below |
| `PTHF` | failed paths of an actor at one spot, and the move that waits | below |
| `PKRN` | the step each actor is at in its package, and its flight | actors |
| `PKFN` | what the Find steps of those packages found | actors |
| `PKUN` | the walks of the unloaded actors in those packages | actors |
| `PKTR` | the branches, waiting steps, and sandboxes of those packages | actors |
| `RMOT` | motion types scripts set | below |
| `RDMG` | models and damage stages destruction set | below |
| `RDLK` | doors random doors linked to | below |
| `EQLK` | worn items scripts locked on with prevent removal | below |
| `HNDM` | what the player's hands get back later | below |
| `RUNS` | cast runes that wait on the ground | below |
| `CMST` | combat styles set on placed actors | below |
| `ACAU` | actors to blame for what references do | below |
| `APQL` | qualities scripts gave apparatus records | below |
| `LVRL` | player level each leveled roll froze | below |
| `LVPK` | entries each frozen leveled roll gave | below |
| `ACRC` | race a script gave each placed actor | uint32 count, then per actor: the key, the cell, the uint32 race, and the uint32 `NPC_` base that has it, 0 for a leveled actor |
| `TABS` | temporary bases of leveled actors | below |
| `QDNM` | display names quest aliases gave references | below |
| `SUMM` | save list row: name, level, race, location, play time | below |
| `THMB` | save list picture | below |
| `PIDN` | the player's race, sex, name, and face | player |
| `PCPX` | the player's complexion | player |
| `MRKS` | changed map markers | player |
| `FOGS` | local map fog | player |
| `PMRK` | the player's custom map marker | player |
| `PEXT` | the player's last place outside | player |
| `RIDE` | who rides what, and the player's last ridden horse | player |
| `DYNG` | the time until the `OnDeath` of actors that just died | key, cell, float32 seconds, a byte that is 1 when a killer's key follows |
| `AGRF` | the behaviour graph state of each loaded actor | [graph states](save-graph-states.md) |
| `CRIS` | the get-up time of each corpse that a spell raises | key, cell, float32 seconds |
| `RGDL` | the bodies of each corpse, in world space | key, cell, body count byte; per body: position, rotation quaternion (x, y, z, w), a byte that is 1 when two speeds follow |
| `OBDY` | the bodies of each object with several that physics moved | as `RGDL` |

`TILT` is a uint32 entry count, then per tilted actor its key and two float32 values, pitch and
roll. An actor on level ground writes no entry.

`HRVS` is a uint32 entry count, then one key and one cell per harvested reference. An entry
means harvested, so it has no other field. `HRVD` is a uint32 entry count, then one key and a
float32 game day per harvest with a known day. A decoder applies it after `HRVS` and ignores a key
that `HRVS` does not name. The day is kept; a plant grows back when its cell
resets ([cell reset](../world/cell-reset.md)), not on a day count.

`LOCK` is a uint32 entry count, then per changed lock: the key, the cell, a locked byte (0 or
1), the `XLOC` level byte, and the key `KEYM` as a uint32 FormID (0 for none). A lock that
still matches its `XLOC` writes no entry. See [locks](../world/locks.md).

`RLOC` is a uint32 entry count, then per moved reference: the key, the cell, the cell
that draws it now, in the same cell encoding, and the editor ID of that cell's worldspace as a
string. The string is empty for an interior. A city world and Tamriel share grid coordinates,
so an exterior cell needs its worldspace. The target cell is never absent. A reference
moved back to its plugin cell writes no entry. See
[reference identity](../core/reference-identity.md).

`PTHF` is a uint32 entry count, then per actor: the key, the cell, the number of failures as a byte,
the place of the last one as three float32, and a space byte. The byte is 0 for an unknown space, 1
for an interior, which a uint32 cell FormID follows, and 2 for a worldspace, which its editor ID as
a string follows. Then a move byte follows: 0 for none, or 1 with five float32, the point, the
radius of the body, and the seconds the move has waited. See
[when a path fails](../../skyrim/ai/failed-paths.md#counting-failures).

`RMOT` is a uint32 entry count, then per reference: the key, the cell, and a motion byte, 1
for dynamic, 4 for keyframed, or 5 for fixed. Any other byte fails the load. A reference no
script set a motion type on writes no entry. See [traps](../physics/traps.md#motion-type).

`RDMG` is a uint32 entry count, then per reference: the key, the cell, the model path as a
string, and the damage stage as a uint32. An empty path keeps the base's model. The stage is
stored plus one, so 0 means no stage was set, which draws stage 0. A reference no
destruction stage changed writes no entry. See
[destruction](../../skyrim/scripting/papyrus-destruction.md#in-the-game).

`RDLK` is a uint32 entry count, then per linked door: the key, the cell, and the key of the
door it leads to. Both doors of a link write an entry. Then comes a uint32 count, and per base
`DOOR` record the key and a uint32: the index of the destination its last search tried. A chunk
that ends before this second list still loads. See
[random doors](../world/random-doors.md).

`EQLK` is a uint32 entry count, then per actor: the key, the cell, a uint32 item count, and
one uint32 FormID per item that `EquipItem` locked on with `abPreventRemoval`. An actor with
no lock writes no entry ([armour, equip rule](../../skyrim/formats/armor.md#equip-rule)).

`HNDM` is a uint32 entry count, then per actor: the key, the cell, and four forms, which are the
left and the right form remembered before something filled both hands, and the left and the right
form a bound weapon replaced. A byte then says whether a beast form put the hands aside; if it is
not 0, four more forms follow: the left and the right spell, and the left and the right form
remembered at that time. A form is one byte: 0 for none, 1 with a uint32 FormID for an item, and 2
with a key for a spell. An actor with nothing to get back writes no entry
([hands](../../skyrim/items/hands.md#what-it-replaces)).

`RUNS` is a uint32 rune count, then per rune: the key of the spell, the key of the caster, the hand
(0 left, 1 right, 255 none), a flags byte, and a uint32 count of spell entries. The flags are 1 for
a dual cast, 2 for no caster, 4 for a script's cast that teaches the player when it lands, and 8
for a rune that ignores the player. Each entry has its float32 magnitude, its uint32 area, and its
uint32 duration. Then come the position as three float32 values, the cell, the float32 age, and a
byte that says whether the rune was set off. If it was, the key of the actor that set it off and
the float32 seconds that are left follow. A rune whose spell is gone after the load is dropped
([runes](../../skyrim/magic/runes.md#in-a-save)).

`ACAU` is a uint32 entry count, then per reference: the key, the cell, the key of the actor, and its
position as three float32 values. A reference without a cause writes no entry. See
[SetActorCause](../scripting/papyrus-world-reads.md#setactorcause).

`CMST` is a uint32 entry count, then per actor: the key, the cell, and the key of the `CSTY` record
set on that actor. An actor without a style of its own writes no entry. A style whose record is
missing after the load has no effect ([combat style](../../skyrim/formats/combat-style.md#actors)).

`APQL` is a uint32 entry count, then the key and cell of the player, a uint32 item count, and per
apparatus record a uint32 FormID and the int32 quality `Apparatus.SetQuality` gave it. Without a
changed quality there is no chunk.

`LVRL` is a uint32 entry count, then per reference: the key, the cell, and the player level
as a uint32. A level below 1 is dropped, so that reference rolls at the live level. See
[leveled lists](../items/leveled-lists.md).

`LVPK` is a uint32 entry count, then per reference: the key, the cell, the player level again, and
a uint32 request count. A request is the `LVLN`, `LVLI`, or `LVSP` list (uint32 FormID), the int32
count asked of it, and a uint32 pick count. A pick is the int32 count it gives and the entry: the
uint32 FormID, level, and count, and one byte. When that byte is 1, the owner (uint32, 0 for none),
the owner condition (uint32), and the item condition (float32) follow. A list that gave nothing
keeps a request with no pick. Without the chunk, the lists pick again at the saved level.

`TABS` is a uint32 entry count, then per entry: the key of the actor, the cell, a uint8, and the key
of a temporary base. The uint8 is 0 for the actor's own base and 1 for the base a script placed it
with. An actor whose base no script asked for writes no entry. See
[the base of a leveled actor](../items/leveled-lists.md#the-base-of-a-leveled-actor).

`QDNM` is a uint32 entry count, then per named reference: the key, the cell, the `MESG` as a
uint32 load-order FormID (0 for none), the quest's load-order FormID, and the run as a uint32.
See [display names](../../skyrim/ui/journal.md#display-names).

`SUMM` holds the character name (string), the level (uint16), the race name and the
location name (strings), and the real play time in seconds (float64, finite, not negative).
`THMB` holds a uint16 width and height, each 1 to 512, then width times height RGBA8
pixels, top row first. The save list reads only these two chunks and skips the others
by their length ([title menu](../ui/main-menu.md)). `CLOK` is read only when a save loads.

`AVGN` is an old tag that `AVOV` replaced; it is now skipped.

`GALC` is exactly 8 bytes: a uint64, the next number the generated-reference allocator gives
out. Without `GALC`, the allocator starts at 1.

`RDLT` is a uint32 entry count, then entries:

| type | field | notes |
| --- | --- | --- |
| key | key | the reference |
| cell | cell | where the reference was when it changed |
| uint8 | componentCount | components that follow |
| bytes | components | in strictly ascending tag order |

A key is a tag byte: 0 plugin (string plugin name, uint32 object ID) or 1 generated (uint64
sequence). A cell is a tag byte: 0 absent, 1 exterior (int32 x, int32 y), 2 interior (uint32
raw cell FormID). Every chunk uses these two encodings.

| tag | component | payload |
| --- | --- | --- |
| 0 | enable state | one byte, 0 or 1 |
| 1 | transform | position x/y/z, rotation x/y/z, scale: seven float32 |
| 2 | activation | uint32 count, open byte, has-last-activator byte, then a key if that byte is 1 |
| 3 | deletion | one byte, 0 or 1 |

The tag numbers are written out in the code, not taken from the declaration order of the
Swift enum, because that order can change and these bytes cannot. Inventory and spawns are
component kinds in the store, but they have no tag here. They travel in their own chunks,
so an older build can skip them. An entry whose only component is one of those is not in
`RDLT` at all.

## Version policy

A new chunk tag needs no `formatVersion` change. An older build loses that chunk's feature
and nothing else.

A version change is needed for a new payload layout in an existing chunk, a new component
kind inside `RDLT`, or a changed component payload. So new state gets its own chunk. When
old entries are flat and have no per-entry length, a new field cannot be appended without
breaking older readers, so it goes into a new sibling chunk (`QALS` beside `QSTS`, `STOL`
beside `INVN`, `CRVG` beside `CRIM`).

`formatVersion` must match exactly. Any other value fails with `unsupportedVersion(found:)`.

## Errors and normalization

A boolean byte must be exactly 0 or 1. Every count is checked against the remaining bytes
divided by the smallest element size, before memory is reserved.

| case | meaning |
| --- | --- |
| `badMagic` | the first four bytes are not `OSAV` |
| `unsupportedVersion(found:)` | a layout version this build does not read |
| `truncated(context:)` | the file ends inside a structure; `context` names it |
| `invalidCount(chunk:count:remaining:)` | a count cannot fit in the bytes left |
| `invalidValue(context:)` | a value the format does not define: a bad boolean, an unknown tag, or components out of order |
| `chunkBoundsViolation(tag:)` | a chunk runs past the end of the file |
| `fingerprintMismatch(reason:)` | the save was made with a different load order |

Some bad values are corrected instead of rejected, when one bad value should not cost the
whole save. The chunk pages say which. The rule: a value this build wrote from a closed list
(a tag, a slot, a kind) is an error when unknown. A number that is out of range is fixed.

Encoding never fails. A string longer than 64 KiB is cut at the last whole UTF-8 character
that fits.

## Where saves live

Saves go in `~/Library/Application Support/OpenSky/Saves/`, as `<slot>.osav`. Never in the
repository and never in the game install. A slot name may contain only a small set of
characters, because it comes from a text field.

A save is written in three steps:

1. Write a temporary file in the same folder. A rename is atomic only inside one file
   system, and `/tmp` may be on another.
2. Flush the file to disk before closing it. Without this, after a power loss the rename can
   land before the data, and the file is full of zeros.
3. Move older copies one step back, then rename the new file over the old save. A crash or a
   full disk leaves the old save whole.

Like the game, OpenSky keeps one backup of a save it overwrites. The old `quick.osav` becomes
`quick.osav.bak`, and an older `.bak` is dropped. With more backups, the next ones are
`.osav.bak.bak` and so on, the newest with the fewest suffixes. A new slot makes no backup.
The save list shows only `.osav` files. How the game writes and backs up its own saves is on
[the Skyrim page](../../skyrim/saves/backups.md).

On any failure the temporary file is removed. There is no compression: saves hold changes,
not whole worlds, so they are small and easy to read in a hex editor.
