---
type: Game Behaviour
title: Locomotion graph
description: The behavior graph names the player's movement uses, the Direction unit, and how the game
  drives the graph through action records.
tags: [engine, animation, behavior, locomotion, player]
---

# Locomotion graph

## Names

Every name comes from the census of the install's own behavior files
([HKX behavior graph objects](../formats/hkx-behavior.md)), not from memory. `0_master.hkx` alone
declares 230 variables and 1,217 events, and a name that only sounds right resolves to nothing.

The graph's speed sampler writes `SpeedSampled` from `Speed` through the [speed
data](../formats/speed-data.md) table, so the blend plays feet at the speed the body moves.
`TurnDelta` is the yaw rate times -57.2958, the game's heading turning clockwise (clean-room read of
`SkyrimSE.exe`, 2026-11-07).

The `Direction` unit comes from the graph data. `MT_Direction_Blend` in `mt_behavior.hkx` is a
cyclic parametric blender over 0 to 1, with `MT_ForwardBlend` at 0, `MT_RightBlend` at 0.25,
`MT_BackwardBlend` at 0.5, and `MT_LeftBlend` at 0.75.

## How the game drives the graph

Behaviour described from a clean-room read of `SkyrimSE.exe` 1.7.104.0, 2026-11-16, which
returned behaviour only. Not yet confirmed in the reference game.

The game does not raise `moveStart`, `SprintStart`, or `JumpLandEnd` by name; those names are not in
the program. It performs action records (`AACT`) from `Skyrim.esm`, and the idles attached to those
actions send the graph events.

```mermaid
flowchart LR
    MS[Movement state changes] -- "to moving" --> AMS[ActionMoveStart]
    MS -- "to stopped" --> AMT[ActionMoveStop]
    MS -- "other change" --> CF[Other action<br/>sets CyclicFreeze or CyclicCrossBlend]
    SW[Sprint switch] --> ASP[ActionSprintStart or ActionSprintStop]
    FL[Per-frame fall and land check] -- "fall begins" --> AF[ActionFall]
    FL -- "touch down" --> AL[ActionLand]
    AMS --> I[Idle of the action]
    AMT --> I
    ASP --> I
    AF --> I
    AL --> I
    I --> G[Graph event]
```

- The player's actions, and maybe a mount's, go through one shared action queue. NPCs perform them
  directly.
- The landing sends only `ActionLand`. Nothing on that path sends `ActionMoveStart` or
  `ActionSprintStart`, on landing or after the landing clip.
- The program handles these graph variables by name: `Speed`, `Direction`, `SpeedSampled`,
  `IsSprinting`, `iSyncSprintState`, `iSyncForwardState`, `iSyncIdleLocomotion`, `bInJumpState`,
  `VelocityZ`, `bCrashLand`, and `LandTypeIndex`. A read of `bInJumpState` blocks mounting. Which of
  them are written every frame was not found.
