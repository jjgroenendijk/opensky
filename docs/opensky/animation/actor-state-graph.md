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
| `weapAdj` | real | The player's weight and worn armour ([weapon adjust](../../skyrim/animation/weapon-adjust.md)) | The expression that weights the [body-weight layer](behavior-clips.md#body-weight-layer) |
| `attackPowerStartTime`, `attackIntroLength`, `attackComboStartFraction` | real | 0.3666667, 0, and 0.5 ([attack timing](../../skyrim/animation/actor-state-graph.md#attack-timing)) | Attack blends |

A sheathed weapon picks the unarmed child, so OpenSky writes 0 then.

OpenSky writes `iGetUpType` 1 or 2 each step on the player's graph, which picks the same child. An
NPC's graph gets the value just before its `GetUpStart`. A raised corpse gets 0 before its
`GetUpBegin`. OpenSky uses the point where the body lies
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

## How OpenSky reads `iState`

OpenSky never writes `iState`. The tagging generators of the graph push their values, and the graph
instance keeps the one with the highest priority ([how the game picks
`iState`](../../skyrim/animation/actor-state-graph.md#how-the-game-picks-istate)). This holds for
the player's two graphs and for every NPC and creature. The speed sampler reads the same value.

The numbers of the `iState_*` constants come from the graph, so a graph with other numbers still
works. `openskycli hkx meshes\actors\character\behaviors\0_master.hkx --raise DrunkStart --raise
moveStart` shows the states and the tag.

## Who moves the actor

Two flags of the graph say whether the clip or the game moves the actor. `GraphMotionDrive` reads
them for the player, NPCs, and creatures. For the player, the flags and the motion come from the
graph of the view in use, and the clip turns the camera's heading with the body:

| Flag set | Moves the actor | Turns the actor |
| --- | --- | --- |
| None | The game's speed | The game or the controls |
| `bAnimationDriven` | The clip | The clip |
| `bAllowRotation` | The clip | The clip, and the game or the controls |

## Perk states

The combat runtime writes the perk flags while the perk applies. The graph then tags the perk's
state. This shows it:

```sh
openskycli hkx meshes\actors\character\behaviors\0_master.hkx --set iLeftHandType=10 \
  --set iRightHandType=1 --set bPerkShieldCharge=1 --raise weapEquip --raise blockStart
```

`openskycli game debug perk <editorID> [on|off]` gives or takes a perk. `state player` gives
`perks`, `cloak`, and `graph.perkState`. The Player & Locomotion panel shows `iState` by its
constant's name.

## Drunk actors

An actor is drunk while its `iState` equals `iState_NPCDrunk`. `openskycli game debug drunk <ref>
on|off` raises the event on a running actor. `state player` and `state actors` give `drunk` and
`iState`. OpenSky loses the drunk state when the graph stops.

## How `iCombatStance` is encoded

OpenSky sends the stance events and leaves `iCombatStance` to the graph. The mount of a rider gets
`combatStanceStart` when the rider's weapon is drawn and `combatStanceStop` when it is put away. An
NPC animal gets them from its own draw and sheathe.

## Variables left unwritten

OpenSky keeps the graph's own value for the tuning values ([gap report](../tools/gaps.md)). The gap
report counts the two names the game leaves at the graph's value as "left at the graph's value by
the game". [WARNING] No player cast was observed. OpenSky writes `IsInCastState` 1 while the player
casts, and no source confirms that the game does.
