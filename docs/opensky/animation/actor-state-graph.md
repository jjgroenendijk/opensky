---
type: Subsystem
title: Actor state graph variables
description: "The variables OpenSky writes into an actor behaviour graph, and how it reads iState tags, drunk actors, and the outputs the graph publishes."
tags: [engine, animation, behavior, player]
---

# Actor state graph variables

The game's rules are on [the Skyrim page](../../skyrim/animation/actor-state-graph.md). This page
lists what OpenSky writes into the behaviour graphs, and what it reads back.

## Inputs the engine writes

The locomotion bridge writes these each step, to both the third-person and the first-person graph.

| Variable | Type | Written as | Bound in the graph to |
| --- | --- | --- | --- |
| `bHeadTracking` | bool | The Head tracking setting | `BSLookAtModifier.lookAtTarget` |
| `TargetLocation` | quad | A point 1024 units along the camera view, world space | `BSLookAtModifier.targetLocation` |
| `camerafromx`, `camerafromy`, `camerafromz` | real | The camera position | Look and aim modifiers |
| `Pitch` | real | Camera pitch in radians, positive up | `hkbTwistModifier` in the bow aim |
| `bSprintOK` | bool | False when the stamina gate refuses a sprint | Sprint transition conditions |
| `iWantBlock` | int32 | 1 while the block key is held | Block and bow zoom conditions |
| `bWantCastLeft`, `bWantCastRight` | bool | True while that hand casts | `BSEventOnFalseToTrueModifier` |
| `bWantCastVoice` | bool | True while the player inhales a shout ([shouts](../magic/shouts.md)) | `BSEventOnFalseToTrueModifier` raising `BeginCastVoice` |
| `IsInCastState` | real | 1 while either hand casts, else 0 | Cast blends |
| `iRightHandEquipped`, `iLeftHandEquipped` | int32 | That hand's own type while drawn, else 0 ([drawn hands](../../skyrim/animation/actor-state-graph.md#drawn-hands)) | Jump, sprint, stagger, and shout selectors |
| `IsBeastRace` | bool | The race has the `IsBeastRace` keyword | The unarmed attack selector |
| `iGetUpType` | int32 | 2 while swimming or deep in water, else 1 | The get-up pose matcher |
| `weapAdj` | real | The player's weight / 100 | The expression that weights the [body-weight layer](behavior-clips.md#body-weight-layer) |
| `attackPowerStartTime`, `attackIntroLength`, `attackComboStartFraction` | real | 0.3666667, 0, and 0.5 ([attack timing](../../skyrim/animation/actor-state-graph.md#attack-timing)) | Attack blends |
| `iState` | int32 | The value of one `iState_*` constant | State conditions |

A sheathed weapon picks the unarmed child, so OpenSky writes 0 then.

OpenSky writes `iGetUpType` 1 or 2 each step on the player's graph, which picks the same child. An
NPC's graph gets the value just before its `GetUpStart`. OpenSky uses the point where the body lies
as its root, and counts missing ground as water only where there is water. [WARNING] The sign of
`Pitch` on the spine twist is not yet checked against the game. The look distance of
`TargetLocation` is OpenSky's own.

## Drawn hands

OpenSky checks each resident NPC's two type variables every fixed step and writes them when
they differ from what its hands hold, so a new graph and an equipment change are covered. It
writes the drawn hands when its draw or sheathe completes, and 0 when it dies.

For the player, the type variables take the new numbers at the equipment change. The two
`Equipped` variables keep the numbers of the last draw request until the next completed draw or
sheathe. A weapon replaced by fists, a staff, a spell, or a torch is put away and not drawn
again. A weapon replaced by another weapon still plays a sheathe and a draw.

## Attack timing

OpenSky writes the player's attack values each step and leaves NPC graphs alone. `openskycli hkx
<graph> --bindings attack` lists the bindings.

## How `iState` is encoded

OpenSky reads the `iState_*` numbers from the graph instead of hard-coding them, so a graph with
other numbers still works. When the graph declares no constant for the state, `iState` is not
written. The state is picked in a fixed order. The first match wins:

1. An attack: a power attack, a two-handed attack, or a plain attack.
2. A guard (`iState_NPCBlocking`), or `iState_NPCBlockingShieldCharge` while the graph tags it.
3. A fully drawn bow (`iState_NPCBowDrawn`), or `iState_NPCBowDrawnQuickShot` while the graph
   tags it.
4. A cast in either hand (`iState_NPCMagicCasting`).
5. Riding: `iState_HorseSprint` while the mount sprints, else `iState_NPCHorse`. `bIsRiding` is
   true while the player sits on a mount ([riding](../world/riding.md)).
6. Drunk (`iState_NPCDrunk`), while the graph tags it (see below).
7. A sprint or sneak gait.
8. A drawn weapon, by the right-hand type: one-handed, two-handed, bow or crossbow, or staff or
   spell. The type uses the `iRightHandType` encoding ([combat graph
   names](../combat/graph-names.md)).
9. Otherwise `iState_NPCDefault`.

[INFO] This order is OpenSky's own. No source states the game's order.

## Perk states

The combat runtime writes the perk flags while the perk applies. OpenSky reports the perk state tag
through `iState`, as it does for drunk. This shows it:

```sh
openskycli hkx meshes\actors\character\behaviors\0_master.hkx --set iLeftHandType=10 \
  --set iRightHandType=1 --set bPerkShieldCharge=1 --raise weapEquip --raise blockStart
```

`openskycli game debug perk <editorID> [on|off]` gives or takes a perk. `state player` gives
`perks`, `cloak`, and `graph.perkState`. The Player & Locomotion panel shows `iState` by its
constant's name.

## Drunk actors

OpenSky reads the tag with the highest `m_iPriority`; on a tie the first one reached wins. No source
states the game's tie rule. OpenSky treats an actor as drunk while its graph's tag equals
`iState_NPCDrunk`:

- The player's `iState` takes `iState_NPCDrunk` (step 6 above).
- An NPC's `iState` takes the winning tag's value after each step, and the value the graph
  started with when nothing tags: 0 (`iState_NPCDefault`) for a human, 60 (`iState_HorseDefault`)
  for a horse.

## How the game picks `iState`

OpenSky does this for an NPC's walk and run.
`openskycli hkx meshes\actors\character\behaviors\0_master.hkx --raise DrunkStart --raise moveStart`
shows the states and the tag. `openskycli game debug drunk <ref> on|off` raises the event on a
running actor, and `state player` and `state actors` give `drunk` and `iState`.

OpenSky loses the drunk state when the graph stops.

## How `iCombatStance` is encoded

The engine writes `iCombatStance` 1 while the rider's (or the horse's own) weapon is drawn,
and raises the event on the edge. Every actor graph gets the same write, so an NPC horse follows
its rider too.

## Variables left unwritten

OpenSky keeps the graph's own value for the tuning values ([gap report](../tools/gaps.md)). The gap
report counts the two names the game leaves at the graph's value as "left at the graph's value by
the game". [WARNING] No player cast was observed. OpenSky writes `IsInCastState` 1 while the player
casts, and no source confirms that the game does.
