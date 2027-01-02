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

The footstep sets come from `ARMA` `SNDD` on every armature of the third-person body, also when the
player is in first person:

- All 42 body slots count, and the skin armatures count too. A worn piece that takes a slot of a skin
  armature removes that armature. So bare feet give `FSTBarefootFootstepSet`, and boots end it.
- An armature without `SNDD` adds nothing. Bare hands are an example.
- `DefaultFootstepSet`, the `DFTS` default object, is used only when no armature gave a set.

In vanilla nearly every humanoid set is on an armature that covers the feet, so one step normally
plays one set.

An impact can name two sounds. The player's own footstep plays the second one, `IPCT` `NAM1`, and
plays `SNAM` only when there is no `NAM1`. An NPC's footstep always plays `SNAM`. For example,
`FSTGrassWalkLImpact` gives an NPC `FSTGrassWalkLSD` and the player `FSTPlayerGrassWalkLSD`. Of the
242 vanilla impacts whose editor ID starts with `FST`, 236 have a `NAM1`. The other six are the
`JumpUp` impacts.

Footsteps are positional, placed at the feet, not at the listener. That is what makes third person
sound right.

A routed step also shows the `IPCT` impact model at the feet, such as dust
([impacts and decals](../rendering/decals.md)).

## What the game does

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
    E --> I[Distinct footstep sets of every armature, skin included<br/>none: the DFTS default object]
    G --> I
    H --> I
    I --> J{"Gait list"}
    J --> K["swim, then sneak, then sprint flag<br/>then run when the speed place is 0.5 or more<br/>else walk"]
    K --> L[Each set: footstep for the tag and gait<br/>its IPCT for the material plays<br/>NAM1 for the player, SNAM for an NPC]
```

- The tag list comes from the `FSTP` records in the data, such as `FootLeft`, `FootRight`,
  `FootSprintLeft`, `FootScuffLeft`, `FootBack`, `JumpUp`, and `JumpDown`. The player and NPCs
  choose the list by the same rules; only the sound of the impact differs.
- There is no ground check. A foot tag sent in the air plays, on the last ground material. There is
  no rate limit, no minimum time between steps, and no merging of one tag sent twice in a frame.
  So the step rate is the rate of the foot marks in the clips that play, and a clip that runs too
  fast is heard at once ([shared nodes](../animation/behavior-clips.md#behavior-references)).
- Two different worn sets play two sounds per step.

## The land under a step

On land the controller records no ground material. The game looks up the land texture at the
actor's own position each time a step plays, not at the contact point.

1. Count the columns and rows of corners from 0 at the south-west corner of the quadrant.
2. Only a corner whose column plus row is odd counts. Take the nearest one, by flat distance.
3. The strongest texture at that corner wins,
   [as for a hit](../formats/land.md#the-material-under-a-point). The answer kept for hits is not used.

Example: an actor stands 5 units east and 3 units north of corner (0, 0). A hit there uses corner
(0, 0). A step uses corner (1, 0), about 123 units away.

## The gait list

The sprint flag alone decides for the sprinting list. There is no speed test, so a foot tag sent
while a sprinting actor stands still uses the sprinting list too.

The speed place says where the actor's speed lies between walking and running:

1. Take the direction of movement relative to the body's heading, and the quarter it lies in. The
   four quarters are 90 degrees wide, centred on forward, right, back, and left.
2. Take the part of the speed along that quarter's axis: the speed times the cosine of the angle
   to the axis.
3. `W` and `R` are the walk and run speeds of that quarter, from the movement type in use (`MOVT`
   `SPED`). Both are multiplied by the actor's scale and by `SpeedMult` / 100. A `SpeedMult` of 0
   counts as 1.

| Case | Place |
| --- | --- |
| `R` is not above `W` | 0.5, at any speed |
| speed below `W` | 0 |
| speed from `W` to `R` | (speed - `W`) / (`R` - `W`) |
| speed above `R` | speed / `R` |
| no speed table for the actor | the walking list plays |

Example: with `W` 100 and `R` 300, the running list starts at a speed of 200.

Worn or carried weight can lower the run speed, but never below the walk speed. When the actor may
not run, the run speed equals the walk speed. So an over-encumbered player uses the running list,
even at a slow walk.

## The hard landing

When the player lands with fall damage above 0, the game asks for one more sound by editor ID:

| Fall damage | Sound |
| --- | --- |
| above 500 | `FSTLandHardHeavy` |
| above 0, up to 500 | `FSTLandHardLight` |

- The damage is the value after perks and before the difficulty multiplier.
- The sound has no position and follows no object.
- No vanilla record has either editor ID. The game then plays nothing, so the hard landing is
  silent in vanilla. The graph's `JumpDown` step still plays by its own rule.
- An NPC takes fall damage in the same way, but gets no such sound. A race with the "flies" flag
  takes no fall damage and gets none either.

Example: with no perks, the player reaches 500 damage at a fall of about 1,327 units.
