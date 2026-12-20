---
type: Game Behaviour
title: Actor animation clip names
description: "Which animation folders and clip names character and creature skeletons use in the install."
tags: [engine, actors, animation, hkx, skinning, streaming, locomotion]
---

# Actor animation clip names

A character skeleton under `meshes\actors\character\` plays the gendered `mt_` clips. A creature
skeleton sits in a `character assets` folder, such as
`meshes\actors\horse\character assets\skeleton.nif`. Its clips are in the `animations` folder
beside that folder. Creatures name the same clip differently. Examples:

| Creature | Idle | Walk | Run |
| --- | --- | --- | --- |
| horse | `idle.hkx` | `walkforward.hkx` | `runforward.hkx` |
| bear | `mt_idle.hkx` | `walkforward.hkx` | `runforward.hkx` |
| troll | `mtidle_standing.hkx` | `mtwalkforward.hkx` | `mtrunforward.hkx` |
| draugr | `mtidle.hkx` | `mtforward.hkx` | `mtfastforward.hkx` |
| mudcrab | `mainidle.hkx` | `forward_walk.hkx` | `forward_run.hkx` |

The names come from a listing of the install's archives. Some folders differ:

- A folder name can carry a variant: `canine\character assets wolf\`. Then a variant clip, such as
  `mt_idle_wolf.hkx`, is tried before the shared `mt_idle.hkx`.
- The netch uses `characterassets`, without a space.
- A creature with only one gait clip, such as the netch, plays it for both walk and run.
