---
type: Subsystem
title: Effect graphs
description: How the behaviour graphs of effect art and armour addon models run as an actor's
  sub-graphs, what they read from the actor, and how to read them.
tags: [engine, animation, behavior-graph, magic]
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
game sets these variables once on the sub-graph:

| Variable | Value |
| --- | --- |
| `bRightHand` | True for the right hand |
| `bLeftHand` | True for the left hand |
| `iHandType` | The actor's `iRightHandType` or `iLeftHandType` |
| `fCastStrength` | Bound to a value of the actor, which looks like ward strength |

No other variable was seen being copied. The caster also hears the events the art graph raises:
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

## How OpenSky runs them

`EffectGraphCoordinator` runs on the main actor, after the object graphs in the world update.

- Each live visual effect that draws an art model is a candidate, and so is each armour addon
  model a loaded actor or the player wears. The coordinator reads the model's NIF off the main
  actor and loads the project it names. A model that names no graph is remembered and not read
  again.
- An effect at a point, such as an explosion or an impact, also runs its graph. Its graph stands
  at the point and hears no actor's events.
- A new effect or addon starts its own graph instance. The project's decode and clips are shared
  by every effect of the same model. An effect that ends drops its graph.
- `AnimationEventCoordinator.handle` is the one place every animation event passes
  ([animation events](animation-events.md#sources)). It first sends the event to the
  graphs of the effects on the event's source, in effect order. So the graph hears it in the
  same frame.
- A graph that does not declare the event as one of its own events ignores it.
- Before each step, a sub-graph reads its actor's placement and the actor's own graph variables.
  Each variable that both graphs declare, matched by name without case, takes the actor's value.
  So `Speed` or `Direction` in a sub-graph reads the actor's speed and direction. An actor
  without a graph gives its placement only.
- `PlaySubGraphAnimation` sends its event the same way an actor event goes.
  `SetSubGraphFloatVariable` sets the variable on each sub-graph that declares it. From then on,
  that graph keeps the script's value and no longer takes the actor's.
- A `BGSGamebryoSequenceGenerator` the graph reaches names a NIF sequence of the effect's own
  mesh. The effect's particle systems play it ([particles](../rendering/particles.md#sequences)).
  A generator in a referenced behaviour file counts as its parent graph's.
- Each text key a played sequence passes goes to its graph as an event. A sequence the graph has
  just reached stands at 0 s. A clamped sequence passes each key once; a looped one passes them
  again on each lap.
- An event that an effect graph fires goes back to `handle` as an event of the actor. It does
  not go back to the effect graphs, so a graph cannot hear its own event twice.

### Sequence text keys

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

- `mIdleState` plays `mIdle`, or `mIdleStaff` as `iHandType` picks.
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

The addon's graph moves the actor's bones of the same name. A graph bone moves an actor bone only
when the bone's name and its parent's name both match, matched without case, so the local pose
means the same in both rigs. A root bone has no parent and moves nothing. The actor's pose buffer
keeps these bones on each pose the actor's own graph publishes, until the addon graph ends. An
actor without a running graph has no pose buffer, so its addon graphs move nothing.

## Reading them

`openskycli game state effects [ref]` lists each running sub-graph: the effect id or the armour
addon (`armorAddon`), the actor (null at a point), the point, the name, the project, the active
state, the last actor event the graph took, how many it took, and the NIF sequences the last step
played (`sequences`). With a reference, it lists
only the sub-graphs on that actor.

## Where OpenSky differs

- The graph's pose moves the effect model through its own posed copy
  ([posed effect models](../rendering/visual-effects.md#posed-effect-models)). The model's rig
  is matched to the NIF's nodes by name; a rig bone the NIF does not name moves nothing.
- A sub-graph copies every variable it shares with the actor's graph, one way, at each step. The
  game sets only `bRightHand`, `bLeftHand`, `iHandType`, and `fCastStrength`, once, at the
  attach. A value a sub-graph writes does not reach the actor's graph.
- An armour addon's pose reaches the actor one frame late, because sub-graphs step after the
  actor graphs.
