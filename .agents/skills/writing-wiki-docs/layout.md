# Docs layout

Paths are at most three levels under `docs/`: side, area, topic. `docs/images/` is shared and
holds only launcher screenshots. `tools/lint/docs-sides.sh` checks every rule on this page.

## Areas on both sides

Both sides use these names, so that the two halves of a topic sit at matching paths.

| Area | Covers |
| --- | --- |
| `actors` | actor assembly, race and head parts, face morphs, head tracking, beast forms, unloaded actors |
| `ai` | AI process levels, packages, sandbox, navigation and pathing, followers, hostility, detection |
| `animation` | behaviour graphs, animation events, idles, locomotion, paired animations, lip sync |
| `audio` | sound output, actor and footstep sounds, music, sound mix, world sound effects |
| `camera` | player, first-person, free-fly, vehicle, and dialogue cameras, kill cams |
| `combat` | combat behaviour, melee, archery, attacks, hit and bump reactions, projectiles, explosions |
| `crime` | crime reports, bounty, guards, jail, pickpocketing |
| `dialogue` | dialogue rules, conversation scenes, scenes, speech checks, random conversations |
| `items` | inventory and equipment, item instances, alchemy, enchanting, crafting, books, barter, vendors, leveled lists |
| `magic` | magic effects, spellcasting and delivery, shouts, diseases |
| `progression` | actor values, skills, levelling, perks and entry points, training, survival mode, statistics |
| `physics` | collision, dynamic bodies, ragdolls, cloth, grab, water and ground contact, triggers, traps |
| `quests` | quest state, aliases, flags, tracking, the Story Manager, cleared locations |
| `scripting` | the Papyrus virtual machine and its natives, condition functions, global variables, game settings |
| `world` | cells and streaming, doors, interiors, terrain, grass, distant LOD, the game clock, sleep and wait, furniture, activation, locks, vehicles and riding, dragons |
| `sky` | the celestial sky, sky modes, weather and weather events, lightning |
| `ui` | the AS2 runtime, every menu, the HUD, loading screens, the console, messages, maps, movies |
| `saves` | save import and export, runtime state |
| `rendering` | the renderer and the game's shading rules |

Detection goes in `ai`, because it drives combat, sneaking, and crime alike. Every menu goes in
`ui`, the dialogue menu included: a menu page describes a SWF contract and its input, and the
rules behind the menu stay in their own area.

## Areas on one side

- Skyrim: `formats`, every file and record layout of the game.
- OpenSky: `formats` (OpenSky's own save format), `core` (architecture, coordinators, update
  bands, the asset cache, game data location, settings), `decisions`, and `tools`.

Two pages sit directly in `docs/opensky/`: `testing.md` and `unverified-values.md`, the main
list of values chosen without a source. An area keeps its own list in
`docs/opensky/<area>/unverified-values.md`.

## Page types

| Path | `type` |
| --- | --- |
| `skyrim/formats/` | `File Format` |
| any other `skyrim/` area | `Game Behaviour` |
| `opensky/formats/` | `Save Format` |
| `opensky/core/` | `Engine` |
| `opensky/decisions/` | `Decision` |
| `opensky/tools/` | `Tool` |
| any other `opensky/` area | `Subsystem` |
| `opensky/testing.md`, `opensky/unverified-values.md` | `Reference` |
