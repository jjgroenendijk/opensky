---
type: Game Behaviour
title: Footstep sounds
description: How the game plays footsteps from the behaviour graph's own foot events, and which footstep set
  and ground material choose the sound.
tags: [engine, audio, footsteps, behavior-graph, walk-mode]
---

# Footstep sounds

The player's footsteps have no step timer. The vanilla movement clips carry their own footstep
marks: annotations in the animation files, raised as events by the behavior graph. `0_master.hkx`
declares `FootLeft` and `FootRight` as the first two of its 1,217 events. So the graph already says
when a foot lands, at the moment the animation plants it. A rhythm computed from speed would drift
away from the animation the player sees ([behavior runtime](../animation/behavior-runtime.md)).

The records and the chain from tag to sound file are on the [footstep records](../formats/footstep.md)
page. How a surface names its material is on the [material types](../formats/material-type.md) page.

## Which sound

The ground material under the character is passed along too. The impact table is keyed by it, so
snow, wood, grass, and gravel choose different `IPCT` records and different sounds
([walk mode](../world/walk-mode.md)).

The footstep set comes from `ARMA` `SNDD` on the armature of the worn piece. With none, it is
`DefaultFootstepSet`.

Footsteps are positional, placed at the feet, not at the listener. That is what makes third person
sound right.

A routed step also shows the `IPCT` impact model at the feet, such as dust
([impacts and decals](../rendering/decals.md)).

## What the game does

Behaviour described from a clean-room read of `SkyrimSE.exe` 1.7.104.0, 2026-11-16, which
returned behaviour only. Not yet confirmed in the reference game.

```mermaid
flowchart TD
    A[Graph event from an actor] --> B{"Taken by an animation-event handler?"}
    B -- yes --> Z[No footstep]
    B -- no --> C{"Name is a footstep tag of an FSTP record?"}
    C -- no --> Z
    C -- yes --> D{"Feet under water?"}
    D -- yes --> E[Water's material, or the default water material]
    D -- no --> F{"Ground material recorded?"}
    F -- yes --> G[Last ground material of the character controller]
    F -- "no, outdoors" --> H[Landscape texture under the actor]
    F -- "no, indoors" --> Z
    E --> I[Distinct footstep sets of every worn piece<br/>none: the DFTS default object]
    G --> I
    H --> I
    I --> J{"Gait list"}
    J --> K["swim, sneak, sprint flags first<br/>then run at speed ratio 0.5 or more<br/>else walk"]
    K --> L[Each set: footstep for the tag and gait<br/>its IPCT for the material plays]
```

- The tag list comes from the `FSTP` records in the data, such as `FootLeft`, `FootRight`,
  `FootSprintLeft`, `FootScuffLeft`, `FootBack`, `JumpUp`, and `JumpDown`. The player and NPCs
  follow the same rules; only the sound's placement differs a little for the player.
- There is no ground check. A foot tag sent in the air plays, on the last ground material. There is
  no rate limit, no minimum time between steps, and no merging of one tag sent twice in a frame.
  So the step rate is the rate of the foot marks in the clips that play, and a clip that runs too
  fast is heard at once ([shared nodes](../animation/behavior-clips.md#behavior-references)).
- Two different worn sets play two sounds per step.
- A hard landing of the player, with fall damage above 0, plays a heavy landing sound above a
  fall-damage threshold and a light one below it. The threshold starts at 500.
