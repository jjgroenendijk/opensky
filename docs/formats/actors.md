---
type: File Format
title: Actor records (ACHR, NPC_, LVLN/LVLI, RACE, CLAS)
description: Layouts of the actor records, the template flags, and the FaceGen asset paths.
tags: [format, plugin, actors, achr, npc, leveled, template, race, class, facegen]
---

# Actor records

These records place an actor, say what it looks like, and give its stats and AI settings.
[Actor resolution](../engine/actor-resolution.md) explains how OpenSky combines them into a
rendered actor. [Actor values](../engine/actor-values.md) explains how the stat fields become
health, magicka, and stamina. Armor, armature, and outfit records are on
[armor records](armor.md).

Sources:

- UESP "Skyrim Mod:Mod File Format" pages `/ACHR`, `/NPC_`, `/LVLN`, `/LVLI`, `/RACE`,
  and `/CLAS` (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format>).
- xEdit dev-4.1.6 `wbDefinitionsTES5.pas` (template flag masks, `wbAIDT`) and
  `wbDefinitionsCommon.pas` (`wbLeveledListEntry`).
- Creation Kit wiki: "Template Data", "AI Data Tab"
  (<https://ck.uesp.net/wiki/AI_Data_Tab>), and "Race".

All integers and floats are little-endian.

## ACHR

A placed NPC. It has the same shape as REFR and lives in the same CELL child groups. An
ACHR that is persistent in a worldspace is stored under the worldspace persistent cell
([ESM groups](esm.md#worldspace-persistent-cell)).

| field | type | meaning |
| --- | --- | --- |
| `NAME` | FormID | base `NPC_`; required |
| `DATA` | float32[6] | position, then rotation in radians; required |
| `XSCL` | float32 | scale; absent means 1.0 |
| `VMAD` | struct | scripts; see [VMAD](vmad.md) |

Record-header flag `0x800` means "initially disabled": a script must enable the actor
before it appears. Header flag `0x200` means "starts dead". The other fields, such as `XEZN`,
patrol data, `XRGD`/`XRGB`, `XLCM`, `XESP`, `XOWN`, `XLCN`/`XLRL`, and `XLKR` (4 or 8 bytes),
are read as on a REFR ([placed references](placed-references.md#other-refr-and-achr-fields)).

## NPC_

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `FULL` | lstring | name |
| `ACBS` | 24 bytes | flags, template flags, and stats; required |
| `CNAM` | FormID | class (`CLAS`) |
| `DNAM` | 52 bytes | skills and the editor's calculated health, magicka, and stamina |
| `TPLT` | FormID | template, an `NPC_` or an `LVLN` |
| `RNAM` | FormID | race; required |
| `VTCK` | FormID | voice type (`VTYP`) |
| `WNAM` | FormID | skin `ARMO`; absent means the race skin |
| `PNAM` | FormID | head part (`HDPT`); repeated |
| `DOFT` | FormID | default outfit (`OTFT`) |
| `PKID` | FormID | AI package; repeated, in order |
| `SNAM` | struct | faction membership; see [factions](factions.md) |
| `CRIF` | FormID | crime faction, the faction the actor reports crimes to |
| `AIDT` | 20 bytes | AI data |
| `VMAD` | struct | scripts |

`ACBS`:

| offset | type | meaning |
| --- | --- | --- |
| `0x00` | uint32 | flags: `0x01` female, `0x08` respawn, `0x10` auto-calc stats, `0x20` unique, `0x80` PC level multiplier; more below |
| `0x04` | int16 | magicka offset |
| `0x06` | int16 | stamina offset |
| `0x08` | uint16 | level, or level multiplier x1000 when the PC flag is set |
| `0x0A` | uint16 | auto-calc minimum level |
| `0x0C` | uint16 | auto-calc maximum level |
| `0x0E` | uint16 | speed multiplier (actor value 30) |
| `0x10` | uint16 | disposition base |
| `0x12` | uint16 | template flags |
| `0x14` | int16 | health offset |
| `0x16` | int16 | bleedout override, in health points |

`DNAM` holds 18 base skill bytes, 18 skill-modifier bytes, and three int16 values at
`0x24`, `0x26`, and `0x28`: health, magicka, and stamina. UESP calls them "calculated health
(if auto-calc stats is on, otherwise seems to be random)". So they are the editor's own
answer. OpenSky uses them only to check its derivation, never as input. They are signed: a
creature with a negative magicka offset stores a negative value here.

More `ACBS` flags and what the game does with them:

| Bit | Effect |
| --- | --- |
| `0x4` | Chargen face preset. The tint layers are kept at load only with this bit, or when `bUseFaceGenPreprocessedHeads:General` is off. Every `0x4` NPC of a race and sex, except the player's base, is one preset in the race menu |
| `0x100` | The NPC has its own creature sounds. Reading `CSDT` or `CSDI` sets it, and `CSCR` clears it. Set: the sounds come from `CSDT`, `CSDI`, and `CSDC`; clear: from the `CSCR` NPC, one level deep |
| `0x10000` | No blood on a hit: no screen blood when the player is hit, and no spatter or impact effect on the actor. `bDisableAllGore`, or the race flags `0x2000` and `0x4000` together, do the same |
| `0x40000` | The bleedout threshold is the `ACBS` bleedout override ([bleedout](../engine/ragdoll.md#bleedout)) |
| `0x80000` | The actor uses the behaviour graph of the opposite sex, and the graph gets the opposite sex value (1 female, 0 male) |
| `0x100000` | No facial animation: no expressions, blinking, or lip movement, and no expression change on a hit, at death, or from mood |

No reader of `0x4000`, `0x20000`, `0x200000`, `0x4000000`, or `0x10000000` exists.

Template flags say which field groups come from the `TPLT` record: `0x0001` traits,
`0x0002` stats, `0x0004` factions, `0x0008` spell list, `0x0010` AI data, `0x0020` AI
packages, `0x0040` model and animation, `0x0080` base data, `0x0100` inventory, `0x0200`
script, `0x0400` default package list, `0x0800` attack data, `0x1000` keywords. The game
never reads `0x0040`.
[Actor resolution](../engine/actor-resolution.md) lists which fields each flag covers.

`AIDT` uses Creation Kit names. UESP and xEdit agree on every offset.

| offset | type | meaning |
| --- | --- | --- |
| `0x00` | uint8 | aggression: 0 unaggressive, 1 aggressive, 2 very aggressive, 3 frenzied |
| `0x01` | uint8 | confidence: 0 cowardly to 4 foolhardy |
| `0x02` | uint8 | energy, how often the actor moves in a sandbox, 0 to 100 |
| `0x03` | uint8 | morality: 0 any crime to 3 no crime |
| `0x04` | uint8 | mood; the wiki calls it "Not used" |
| `0x05` | uint8 | assistance: 0 helps nobody, 1 helps allies, 2 helps friends and allies |
| `0x06` | uint8 | bit 0: uses aggro radius behavior |
| `0x07` | uint8 | xEdit "Unused"; UESP sees junk |
| `0x08` | uint32 | warn distance |
| `0x0C` | uint32 | warn-or-attack distance |
| `0x10` | uint32 | attack distance |

An `AIDT` shorter than 8 bytes gives no AI data. One that ends before `0x08` has no
distances. An actor without `AIDT` counts as unaggressive.

## LVLN and LVLI

Leveled NPC and leveled item lists share one layout. LVSP (leveled spell) uses it too; see
[shouts and equip slots](shouts-equip-slots.md).

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `LVLD` | uint8 | chance none; UESP says always 0 on LVLN |
| `LVLF` | uint8 | flags: `0x01` all levels, `0x02` each count, `0x04` use all, `0x08` special loot (UESP `LVLI`) |
| `LVLO` | struct | one entry; repeated |

With "use all" set, every entry applies together. For example, `ArmorStormcloakSet` gives
boots, cuirass, gauntlets, and a helmet list. Without it, the game picks one entry.

UESP gives `LVLO` as 12 bytes: uint32 level, FormID, uint32 count. xEdit's
`wbLeveledListEntry` reads uint16 level, 2 padding bytes, FormID, and also accepts an 8-byte
form where the count is 1. Both read the same bytes for normal values. OpenSky accepts both.
A `COED` owner subrecord may follow an `LVLO`. OpenSky also reads `OBND`, the `LLCT` entry
count (advisory; the decoded entries count), `MODL`, and `LVLG`, a `GLOB` that overrides the
chance none. The game never reads `LVLN` `MODL` or `MODT` while it runs. A leveled actor is
resolved to one of its entries before any reference is made, whether a cell, an alias, a
script, the console, or an NPC template places it. So a leveled actor is never a reference's
base, and the entry's model is drawn.

## RACE

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `FULL` | lstring | name |
| `WNAM` | FormID | default skin `ARMO` for an NPC_ without `WNAM` |
| `BOD2`/`BODT` | struct | body template; see [armor records](armor.md) |
| `DATA` | 128 or 164 bytes | form version 40 or 43 |
| `MNAM`/`FNAM` | 0 bytes | marker: the next block is male or female |
| `ANAM` | zstring | skeleton path for the current gender |
| `NAM0` | 0 bytes | opens the head-data blocks |
| `HEAD` | FormID | default head part (`HDPT`); repeated |

`DATA` (source: xEdit `dev-4.1.6`, commit `9fb0168`, `wbRecord(RACE, ...)`):

| offset | type | meaning |
| --- | --- | --- |
| `0x00` | 7 x (int8, int8) + uint16 | skill bonuses: actor value, then bonus |
| `0x10` | float32 x 4 | male and female height, then male and female weight |
| `0x20` | uint32 | flags: `0x1` playable, `0x2` FaceGen head; more under "RACE DATA in the game" |
| `0x24` | float32 x 3 | starting health, magicka, stamina |
| `0x30` | float32 x 4 | base carry weight, base mass, acceleration, deceleration |
| `0x40` | uint32 | size: 0 small, 1 medium, 2 large, 3 extra large |
| `0x44` | int32 x 2 | head and hair biped object; -1 is none |
| `0x4C` | float32 | injured health percent |
| `0x50` | int32 | shield biped object |
| `0x54` | float32 x 3 | health, magicka, stamina regen |
| `0x60` | float32 x 2 | unarmed damage and reach |
| `0x68` | int32 | body biped object |
| `0x6C` | float32 x 4 | aim angle tolerance, flight radius, angular acceleration, angular tolerance |
| `0x7C` | uint32 | flags 2, form version 43 only |
| `0x80` | float32 x 9 | mount, dismount, and mount camera offsets, form version 43 only |

A skill pair with a bonus of zero is an empty slot. `NordRace` gives Two-Handed +10 and
One-Handed, Block, Smithing, Light Armor, and Speech +5, which matches UESP. Every playable
vanilla race has 300 carry weight, mass 1, unarmed damage 4, starting values 50/50/50, and
regen 0.7/3/5 percent of the maximum per second. The Creation Kit says: "Health Regen: The
percentage of total Health that is regenerated each second".

The game's use of the `DATA` values, and of each `DATA` flag, is on [race data](race-data.md).

Skeleton blocks come in this order (seen on `NordRace`): `MNAM`, male `ANAM` + `MODT`,
`FNAM`, female `ANAM` + `MODT`. Later `MNAM`/`FNAM` markers open other blocks, but those
carry `MODL`, not `ANAM`. So each `ANAM` pairs with the marker just before it.

For head data, `NAM0` opens a block, `MNAM` or `FNAM` picks the gender, and each `HEAD`
names a default head part. An `HDPT` pairs each `NAM0` kind with the next `NAM1` path: 0 is
the race morph, 1 is the expression TRI, 2 is the chargen morph. The `HDPT` `EDID` is the
name of the baked `BSDynamicTriShape`. See [TRI](tri.md).

### RACE sections

The same signature means different things in different parts of a `RACE`. OpenSky walks
the fields in order and tracks the current section and sex:

| Opener | Section | Fields in it |
| --- | --- | --- |
| start | skeleton | `ANAM` + `MODT` per sex, `ATKD`/`ATKE` attacks; the `ATKD` field at 0x1C is the attack type keyword, and the game reads no `ATKT` ([attack data](../engine/attack-data.md)) |
| `NAM1` | body | `INDX` + `MODL`/`MODT` per body part, per sex; the game keeps one model per sex |
| `NAM3` | behavior | `MODL`/`MODT` behavior graph per sex, then `NAME` biped names, `MTYP`/`SPED` movement types, `VTCK`, `DNAM`, `HCLF`, `TINL`, `PNAM`, `UNAM`, `ATKR`, `NAM4`, `NAM5`, `NAM7`, `ONAM`, `LNAM`, `NAME`, `QNAM`, `UNES`, `WKMV`, `RNMV`, `SWMV`, `FLMV`, `SNMV`, `SPMV` |
| `NAM0` | head | `HEAD` parts, `MPAI`/`MPAV` morph groups, `RPRM`/`RPRF` presets, `AHCM`/`AHCF` hair colors, `FTSM`/`FTSF` face textures, `DFTM`/`DFTF`, `TINI` tint masks with `TINT`, `TINP`, `TIND`, `TINC`/`TINV`/`TIRS` presets |

`DNAM` in the behaviour section holds two FormIDs: the male, then the female decapitation
armour. Neither stands in for the other. The armour's armatures are matched against the race's
armour race, `RNAM`, or the race itself without one
([idle runtime](../engine/idle-runtime.md#playback)). With an `RNAM`, the race itself is not
tried: an `ARMA` fits when its primary race or one of its extra races is the armour race. The
vanilla races with an armour race:

| Race | Armour race |
| --- | --- |
| `DA13AfflictedRace` | `BretonRace` |
| `DLC1NordRace`, `DLC2MiraakRace` | `NordRace` |
| `DLC1_BF_ChaurusRace` | `ChaurusRace` |
| `DLC2DremoraRace` | `DremoraRace` |
| `DLC2WerebearBeastRace` | `WerewolfBeastRace` |
| `DLC2ExpSpiderPackmuleRace`, `DLC2ThirskRieklingRace` | another `Dragonborn.esm` race |

`MNAM` and `FNAM` switch the sex inside a section. An `MTYP` counts only with a `SPED` after it,
and that `SPED` replaces the `MOVT`'s speeds for the race
([movement types](movement-types.md)).

`TINL` is named "Total Number of Tints in List", and xEdit marks it "Needs Count Updated".
On the install it equals the mask count plus the preset count on only 9 of 66 races; on
the rest it is larger, for example 1139 on `NordRace` against 67 masks and 1065 presets.
OpenSky keeps it as a number and does not check it. The game skips `TINL` when it loads, so
the count has no effect. `NordRace` stores it before `NAM1`, not in the behaviour section.

### Other RACE fields in the game

- `VNAM` equipment types: with no `VNAM`, every type but crossbow (`0xFFFFEFFF`). On a record
  of form version below 42 the crossbow bit is cleared, then set again only for a playable race
  (`DATA` `0x1`) that can dual wield (`0x40000000`). The game never refuses an equip because of
  `VNAM`, and shows no message. It reads `VNAM` in four places: the race prepares animation sets
  only for its allowed types and pairs of them; the combat AI lists a weapon (melee, bow, crossbow,
  or staff) only when its type bit is set; a race that allows any melee type (bits 1 to 6) rates
  its unarmed attack at `fDamageUnarmedPenalty` (0.2) times its normal rating and gets a left-hand
  block entry (block with no shield, score 1.0); and a disarmed actor tries to pick up a weapon
  only when its race allows bits 1 to 9 and has `DATA` `0x10000000`
  (`fCombatAcquireWeaponDisarmedTime` 2, `fCombatAcquireWeaponMinimumTargetDistance` 384). See
  [combat equipment choice](../engine/combat-equipment.md).
- `QNAM` and `UNES`: read only by the combat AI's list of usable items. A slot with no parents
  passes when it is in `QNAM`; one with parents passes through them, all of them with its "use
  all parents" flag, else any one. So `EitherHand` passes for a race with `RightHand` or
  `LeftHand`. The test covers spells, scrolls, torches, weapons, and staffs. The unarmed weapon
  takes the race's `UNES` slot, which must pass `QNAM`; none leaves the actor no unarmed option.
  A race that can dual wield treats a right-hand staff, and with the combat style's dual-wield
  flag every right-hand melee weapon, unarmed included, as either hand. Humanoids have `UNES`
  `BothHands` and `QNAM` `RightHand`, `LeftHand`, `Voice`, `Potion`; animals `RightHand`; giants
  and draugr `UNES` `EitherHand`.
- `PNAM` and `UNAM` (5 and 3 on every vanilla race), the body models, and the race `BOD2`
  (`0x8000025C` on playable races) have no reader. The skin armour and its addons decide the body.
- `HCLF`: an NPC without its own `HCLF` takes the race's for its sex, else colour 0, black
  ([head parts](head-parts.md)).
- `VTCK`: an NPC without a voice type, after its template, takes the race's for its sex. A zero
  entry, or a 4-byte `VTCK`, becomes voice type `0x2D` for male and `0x2E` for female. The
  player's voice always comes from the "Player Voice" default objects: `DOBJ` tag `PVMA` for a
  male player and `PVFA` for a female one.
- `NAM4` and `NAM5`: `NAM4` is the material of every hit on an actor of this race, unless a block
  or a bash picks another. `NAM5` is the impact data set of a hit by this race with no weapon or
  the default unarmed weapon, so its claws, bites, and fists
  ([melee combat](../engine/melee-combat.md#impact-sound)).
- `ONAM` and `LNAM`: the loot sounds ([actor sounds](../engine/actor-sounds.md#loot-sounds)).
- An NPC's tint layers are read only with `ACBS` flag `0x4`, or with
  `bUseFaceGenPreprocessedHeads:General` 0; otherwise its baked head is used. A layer matches the
  race mask with the same `TINI`, not the mask at the same place in the list.
- The race's default `HEAD` parts are added only for the head part types the NPC lacks.

### NPC_ details

Fields beyond the ones above, read into the actor's details:

| Field | Type | Meaning |
| --- | --- | --- |
| `SHRT` | lstring | Short name, for `<Alias.ShortName=...>` text |
| `KWDA` | FormID array | Keywords |
| `NAM6`, `NAM7` | float | Height and weight |
| `NAM8` | uint32 | Sound level |
| `QNAM` | 3 floats | Texture lighting color: the skin tone ([head parts](head-parts.md#hdpt)) |
| `NAM9` | 19 floats | Face morph values |
| `NAMA` | 4 int32 | Face parts: nose, unknown, eyes, mouth |
| `TINI`, `TINC`, `TINV`, `TIAS` | struct | One tint layer: index, RGBA color, interpolation, preset (int16) |
| `CSDT`, `CSDI`, `CSDC` | struct | Sound type, then sound and chance pairs |
| `INAM`, `ANAM`, `ATKR`, `ZNAM`, `GNAM`, `HCLF` | FormID | Death item, far-away model, attack race, combat style, gift filter, hair color |
| `NAM4`, `NAM5`, `HNAM` | bytes | Skipped by the game at load |
| `FNAM` | uint16 | Read and thrown away |
| `SPOR`, `OCOR`, `GWOR`, `ECOR` | FormID | Spectator, observe dead, guard warn, and combat package lists |
| `DPLT`, `SOFT`, `CSCR`, `FTST` | FormID | Default package list, sleeping outfit, sound parent, head texture |

The actor also reads the destruction, attack, and inventory groups; see
[records](records.md).

#### Tint swatches

`TIAS` names a preset of the race. Before it is read it is -1. When the NPC is set up after load,
the game takes each layer's `TINI`, finds the race tint mask with that index for the NPC's sex,
and looks through that mask's presets in order for the first `TIRS` equal to `TIAS`.

- A match replaces the layer's colour with the `CLFM` colour of that preset's `TINC`. `TINV` does
  not change.
- No match changes nothing: the layer keeps its own `TINC`.
- A match whose preset has no `TINC` logs a warning, sets the layer's preset to -1, and keeps the
  layer's colour.

Example: `KhajiitMalePreset10` has a layer with `TINI` 1 and `TIAS` 46, so its colour comes from
the Khajiit male mask 1 preset whose `TIRS` is 46. `Skyrim.esm` has 26,370 layers with `TIAS` 0
or more and 6,680 with -1.

An actor uses its `DEST` destruction data only when it has at least one `DSTD` stage. For an
actor the stage percent is current Health over base Health, without modifiers, times 100;
the `DEST` health is not used. A stage is reached when the percent is at or below the stage's
health percent, rounded up. Each health hit above 0 first lowers Health, then runs this
check. The actor is destroyed at 0 Health. Stage flag `0x01` (cap damage) stops Health at the
stage percent of base Health. Example: `dunSnaplegSpriggan` (stage at 10%) with base Health
200 reaches its stage at 20 Health, not at 25 (12.5%, rounded up to 13). Only 2 vanilla
`NPC_` have `DEST`: `EncSprigganSwarm` with no stage, so it is never destructible, and
`dunSnaplegSpriggan` with one. `RACE` never reads `DEST`.

How the game uses some of them:

- `NAM6` height 0 counts as 1. The height multiplies the reference scale.
- `NAM8` sound level, default 1. A value above 4 counts as 1. It is the noise of the actor's
  attacks when no weapon gives one: 0 loud (`iSoundLevelLoud`, 100), 1 normal
  (`iSoundLevelNormal`, 50), 2 silent (`iSoundLevelSilent`, 0; `Skyrim.esm` sets 10), 3 very
  loud (`iSoundLevelVeryLoud`, 200), 4 none (0). The noise also starts the
  `fActorAlertSoundTimer` timer.
- `ATKR` names an attack race. Its attacks merge with the NPC's own, matched by `ATKE` event
  name ([attack data](../engine/attack-data.md#which-list-an-actor-uses)).
- `ANAM` is a far-away model, an `ARMO`. `DNAM` byte 44 is its distance, a float clamped to
  65,535 and kept as a whole number; 0 turns it off. It applies only to an actor with 3D and
  AI whose parent cell is the worldspace's persistent cell, which the game makes at run time.
  A worldspace with parent flag `0x40` (use sky cell) uses its parent's cell. When the camera
  is further away than the distance, the game adds one `ANAM` item if the actor has none,
  equips it, and refreshes the actor's 3D. When the camera comes back within range, the game
  removes the item from the inventory, not only from the body. An actor the player rides, or
  that carries the player, never switches. 66 `NPC_` in the five masters have `ANAM`, nearly
  all dragons: 60 use distance 10,000 and 6 use 0. No `RACE` field and no setting changes it.
  OpenSky treats every persistent actor in a worldspace as one of the persistent cell, and
  measures from the camera to the actor's feet once a frame, after the vehicles move.
- `SHRT` is read only by the text tag `<Alias.ShortName=X>` in quest, objective, dialogue, and
  book text. An empty `SHRT` gives the full name. The same tag handler also fills `Pronoun`
  (he, she), `PronounObj` (him, her), `PronounPos` (his, hers), `PronounPosObj` (his, her),
  `PronounRef` and `PronounInt` (himself, herself), `Gender` (male, female), and `Race` (the
  race name), from the `sPronoun*` and `sGender*` settings.
- `DOFT` and `SOFT`: the items of both outfits go into the actor's inventory as outfit items.
  Only the default outfit is worn. `SetOutfit` with a new outfit takes the old outfit's items
  away, stores the new outfit on the base, adds its items, and equips them at once when the
  actor is enabled. No rule is known that puts the sleep outfit on by itself.
- `QNAM` texture lighting: each float times 255 is kept as a byte.
- `OBND` places a summon: its 2D radius is the room the summon needs
  ([Summon Creature](../engine/magic-archetypes.md)).

## CLAS

The game loads `DESC`, the class description, and never shows it. There is no class menu;
the console command `ShowClassMenu` does nothing.

`DATA` is 36 bytes:

| offset | type | meaning |
| --- | --- | --- |
| `0x00` | uint32 | unknown, "possibly flags" |
| `0x04` | uint8 | trainer skill, as the actor value index minus 6 |
| `0x05` | uint8 | trainer level: the skill level the trainer teaches up to; 0 trains nothing |
| `0x06` | uint8 x 18 | skill weights, for actor values 6 to 23 |
| `0x18` | float32 | bleedout default |
| `0x1C` | uint32 | voice points |
| `0x20` | uint8 x 3 | health, magicka, stamina weights |
| `0x23` | uint8 | flags; UESP: "0x1 seems to indicate guard" |

## FaceGen paths

Each NPC's baked head has two files. The key is the NPC_ that supplies the traits:

```text
meshes\actors\character\facegendata\facegeom\<plugin>\<id8>.nif
textures\actors\character\facegendata\facetint\<plugin>\<id8>.dds
```

`<plugin>` is the lowercased file name of the defining plugin (`skyrim.esm`). `<id8>` is the
FormID as 8 hex digits with the load-order byte set to `00`. The files exist only when the
race has the FaceGen head flag `0x2`. Playable races set it; creature races (cow, dog, bear)
do not. An NPC without head parts (Nazeem has no `PNAM`) still has files.
