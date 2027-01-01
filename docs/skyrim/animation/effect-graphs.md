---
type: Game Behaviour
title: Effect graphs
description: How the behaviour graphs of effect art and armour addon models run as an actor's sub-graphs, what they read from the actor, and how the hand art of a readied spell behaves.
tags: [game, animation, behavior-graph, magic]
---

# Effect graphs

Many magic and shout effects draw an art model whose mesh names a Havok behaviour graph. The mesh
names it with `BSBehaviorGraphExtraData` ([NIF extra data](../formats/nif-extra-data.md)), as a trap
mesh does ([object animation](object-animation.md)). On the install, about 1,250 meshes
carry it, many under `meshes\magic` and `meshes\effects`.

Such a graph waits for the animation events of the actor the effect is on. A shout effect waits
for `Voice_SpellFire_Event`. The casting hand art waits for the start, ready, release, and equipped
events of its hand, not for `MLh_SpellFire_Event` or `MRh_SpellFire_Event`
([hand art](#hand-art-of-a-readied-spell)). These events come from the actor's own clips and graph.
The Creation Kit lists them on its [Animation Events](https://ck.uesp.net/wiki/Animation_Events)
page.

When the art model loads, the game attaches its graph as a sub-graph of the actor's graph. Events
reach it two ways:

- An event sent into the actor's graph from outside, such as an idle or action event, goes to
  the actor's graphs first and then to every sub-graph, recursively. `PlaySubGraphAnimation` uses
  the same path.
- An event the actor's own graph raises also goes to every sub-graph, but not back into the
  actor's graph.

A graph that does not declare the event ignores it. Only the event name passes. At the attach the
game sets the first three variables once on the sub-graph. The fourth is a live channel that the
graph reads again on each update:

| Variable | Value |
| --- | --- |
| `bRightHand` | True for the right hand |
| `bLeftHand` | True for the left hand |
| `iHandType` | The actor's `iRightHandType` or `iLeftHandType` |
| `fCastStrength` | The actor's current `WardPower` divided by its ward cap, 0 when the cap is 0 |

The ward cap is the largest magnitude among the actor's active ward effects. It is set when a ward
starts or ends. Example: a ward of magnitude 60 that has taken 15 points of damage leaves
`WardPower` at 45, so `fCastStrength` is 45 / 60 = 0.75. Both the casting-hand art and the art
effects placed on the actor read the channel.

The caster also hears the events the art graph raises:
a sound event plays a sound at the actor, and `Imod` and `Rimod` seem to add and remove an
image-space modifier.

The game calls these graphs the actor's sub-graphs. The Creation Kit wiki says that art objects
and armour addons can have behaviour graphs, and that both run as sub-graphs of the actor
([SetSubGraphFloatVariable](https://ck.uesp.net/wiki/SetSubGraphFloatVariable_-_Actor)). Two
natives reach them ([Actor Script](https://ck.uesp.net/wiki/Actor_Script)). Both return nothing:

- `PlaySubGraphAnimation(asEventName)` sends the event to every sub-graph of the actor.
- `SetSubGraphFloatVariable(asVariableName, afValue)` sets the variable on every sub-graph.

The SKSE64 source (commit `25b72352`) has no more about sub-graphs. Its `Actor.psc` gives the same
two natives, and SKSE adds no native for them.

## Sequence text keys

The hand effect behaviour `castingwintrofxbehavior01.hkx` shows that sequence text keys reach
the graph. `fireball01handeffects.nif` itself names `Magic\CastingBasic.hkx`, whose behaviour is
`castingfxbehavior01.hkx`. Each hand art mesh, such as `fireball01handeffects.nif`, has the
sequences `mIntro`, `mIdle`, `mReady`, `mCharge`, `mCast`, and `mIdleStaff`.
Each sequence has a `start` key at its first frame and an `end` key at its last. Three
sequences are clamped: `mIntro` (0.033 s), `mCast` (0.667 s), and `mCharge` (6.667 s). The
graph declares `end` as an event. Four of its
transitions take it, to `mIdleState` twice, `mReadyState`, and `mReadySelfCast`. These targets
fit the ends of the clamped sequences: the intro ends in idle, the cast ends in the intro and
then idle, and a charge ends ready.

The hand art appears in its intro state when the draw ends, after the hand's
`MRh_Equipped_Event` or `MLh_Equipped_Event` has passed. Its intro's `end` key then takes it to
idle.

### Hand art of a readied spell

The casting-basic art graph declares only these events, with `?` standing for `R` or `L`:

- the starts `M?h_SpellAimedStart`, `M?h_SpellSelfStart`, `M?h_SpellAimedConcentrationStart`,
  `M?h_SpellSelfConcentrationStart`, and the four `DualMagic_` starts;
- `M?h_SpellReady_Event`, `M?h_SpellRelease_Event`, and `M?h_Equipped_Event`;
- `end`, from the sequence text keys.

It has no `SpellFire` event and no `CastStop`. The actor's graph raises the others from its idles:
`MRh_SpellReady_Event` is the event of IDLE `ReadyRight` (`042BEB`, under `ReadyRightRoot`),
`MLh_SpellReady_Event` of `ReadyLeft` (`013464`), `MRh_SpellRelease_Event` of `MagicRightRelease`,
and `MRh_Equipped_Event` of `InterruptRight`. The left-hand ones match.

```mermaid
stateDiagram-v2
    [*] --> mIntroState: draw ends, art created
    mIntroState --> mIdleState: end
    mIdleState --> mChargeState: start event
    mChargeState --> mReadyState: SpellReady, or end
    mChargeState --> mCastState: SpellRelease
    mChargeState --> mIdleState: Equipped
    mReadyState --> mCastState: SpellRelease
    mReadyState --> mIdleState: Equipped
    mCastState --> mIntroState: end
    mCastState --> mChargeState: start event
    mIdleState --> mCastConcentration: concentration start
    mCastConcentration --> mIdleState: Equipped
    mIdleState --> DualRightHandIdle: DualMagic_ start
```

- `mIdleState` plays `mIdleStaff` when `iHandType` is 8, a staff, and `mIdle` for every other value
  from 0 to 11.
- `mCastConcentration` plays `mReady`. It leaves only on the hand's `Equipped` event. Whether
  the actor's graph raises that event when a concentration cast stops is not confirmed.
- On a dual cast, one hand's art goes to `DualRightHandIdle`, which plays `mIdleStaff` with every
  emitter off. The other hand's art charges or concentrates.
- At the sheathe the art is removed. It hears no event.

Each sequence turns the emitters of `fireball01handeffects.nif` on or off and sets their birth
rate, in particles per second from the start key to the end key:

| Sequence | `pFireballCore04` | `pFireEmberCloud01` | `pChargeFire` |
| --- | --- | --- | --- |
| `mIntro` | off | off | off |
| `mIdle` | on, 10.8 | on, 7.2 | off |
| `mReady` | on, 18 | on, 24 | off |
| `mCharge` | on, 10.8 | on, 7.2 | on, 30 falling to 2.22 |
| `mCast` | on, 10.8 | on, 7.2 | on, 1.29 falling to 0.15 |
| `mIdleStaff` | off | off | off |

An emitter that no sequence drives stays off. Each emitter controller is driven by the sequence
manager, and its blend interpolators start empty: the bool holds the "invalid" value 2, and the
float the −3.4e38 marker. So nothing spawns before the first sequence plays.

## Armour addon poses

An armour addon mesh that names a graph carries copies of the bones it is skinned to. For
example, `meshes\actors\character\character assets\maletailargonian.nif` names
`AuxBones\Tail\TailProject.hkx` and holds `NPC Pelvis` and `TailBone01` to `TailBone05`. On the
install, 112 armour addon meshes name a graph. Most are skin effects of dragons and vampire lords;
four are the Argonian and Khajiit tails.

The mesh's graph data has a "controls base skeleton" flag; the Argonian tail sets it. With the
flag set, the graph drives the actor's whole model; without it, only the addon's own model. Each
bone of the graph's skeleton, such as `TailBone01` to `TailBone05`, is matched by its exact name
anywhere in that model. On the beast skeleton these are the real tail nodes. A bone with no
matching node is skipped, with no error. Nodes of the mesh that are not in the graph's skeleton,
such as `NPC Pelvis`, `NPC Spine`, and the thighs, are not driven by this graph. For the tail
slot the game copies the actor's `SpeedSampled` and `HorseSpeedSampled` into the tail graph.
