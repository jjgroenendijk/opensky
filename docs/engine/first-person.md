---
type: Subsystem
title: First person
description: The first-person arms - a second behavior graph beside the third-person one, how the
  rig is anchored to the eye, which rig draws and casts in each mode, the depth range that keeps
  the arms in front of walls, the field of view, and first-person equipment models.
tags: [engine, animation, behavior, player, rendering, camera]
---

# First person

In first person the player sees the `_1stperson` arms, drawn from the eye and driven by a second
behavior graph. The install ships the first-person set as a peer of the third-person one, not a
variant of it. It has its own `0_master.hkx` under `meshes\actors\character\_1stperson\behaviors\`,
its own 99-bone `skeletonfirst.hkx`, and its own `skeleton.nif`. So OpenSky runs it as a peer.

## Two graphs, one bridge

The [movement bridge](locomotion-graph.md) holds an optional first-person graph beside the
third-person one. It sends every variable write, every event, and every update to both, in the same
order, in the same fixed step. The two share only the read-only decode. Node state is keyed per
instance, so neither can see the other's clip phase or crossfade. Both get the same input. Neither
leads the other.

Root motion from the first-person graph is dropped. The third-person graph is the one source of
movement ([walk mode](walk-mode.md)). A second graph moving the player would double every
step.

The perspective is the one input that differs. Both vanilla files declare it three times:
`IsFirstPerson` (bool), `i1stPerson` (int) and `fIsFirstPerson` (float). All three are 0 on the
third-person graph and 1 on the first-person one, set at attach and again on every reset.
Transition conditions read them. For example, the first-person `1hm_behavior.hkx` reaches its drawn
weapon idle only through `( iWantBlock == 0 ) && ( i1stPerson == 1 )`. Every other name goes to both
graphs. A miss on either side is counted separately, because the first-person files may spell names
their own way.

The first-person graph plays the clips in `_1stperson\animations\`. They reuse the third-person file
names, so the clip lookup must stay in that folder ([behavior clips](behavior-clips.md)).
With the weapon sheathed, the first-person idle holds the hands below the view, so nothing of the arms
shows. Drawing the weapon or the fists lifts them into the lower corners, as in the game.

## Anchoring the rig

The first-person skeleton has one bone the third-person skeleton does not: `Camera1st [Cam1]`.
In the install it sits at rig-space `(0, 0, 120.5)` with identity rotation, and it does not move
across a stepped movement cycle. So vanilla's movement graph does not animate it.

The game works the other way round. It places the rig's root at the actor, or at the cart's body
while the player rides one, and reads the eye from `Camera1st`. So a clip that moves `Camera1st` or
`NPC Root`, such as a cart seat clip, moves the view ([camera on a vehicle](vehicle-camera.md)).
The game makes up no view bob, but on foot it trails the eye behind the body on a damped spring
([the first-person spring](vehicle-camera.md#the-first-person-spring)).

OpenSky does the same. Each frame the eye is the published first-person pose's `Camera1st`, on the
body's root: the feet turned to the view's yaw on foot, or the seat's root on a vehicle, in
furniture, or on a mount. On foot the eye then trails on the spring. The arms rig is hung from
that eye through the bone, `eyeMatrix * cameraBone.inverse`, so the bone lands exactly on the eye
and the look pitch tips the arms. A rig with no camera bone, or a singular one, uses the
reference height of 120.5 units.

One difference: in a seat whose clip leaves `Camera1st` at rest, OpenSky keeps the eye on the
third-person seat clip's `NPC Head [Head]` bone, as before. A seat set without first-person
clips would otherwise put the eye at standing height over the seat's root.

## Which rig draws

One function decides the whole table, so a mode never disagrees with itself:

| Camera mode | Body drawn | Body casts shadow | Arms drawn | Arms cast shadow |
| --- | --- | --- | --- | --- |
| First person | No | Yes | Yes | No |
| Third person | Yes | Yes | No | No |
| Free fly | Yes | Yes | No | No |

Exactly one rig is drawn in each player mode. The shadow rule is OpenSky's own, because vanilla's
shadow pass is in its renderer and cannot be read from the install. The body casts in first person,
because a player with no shadow looks like a bug. The arms never cast, because they are the same
limbs the body already casts. A second copy at the eye would double the shadow.

The dialogue camera hides the arms. It draws the body only in third person: in first person its eye
is just behind the head, so the body stays hidden ([player camera and body](player-camera.md)).

## Depth

The arms sit 15 to 45 units in front of the eye, but the capsule radius is 24. So a player against a
wall has world geometry nearer than their own hands. This is a deliberate difference from the game:
vanilla's answer is in its renderer and cannot be observed, so OpenSky chooses its own.

The arms are drawn last, with the same projection and pipelines as everything else, into a viewport
whose depth range is squeezed to `[0, 0.02]`. The viewport transform is linear and keeps order, so
depth within the arms is unchanged: a hand behind a forearm stays behind it. Against the world, every
arm fragment is nearer than any world fragment further than `nearPlane / (1 - 0.02)`. With the
10-unit near plane that is about 10.2 units, well inside the capsule, so no world geometry can reach
it.

Two other ways were rejected:

- A second pass with a cleared depth buffer gives the same result, but costs an encoder and a
  full-screen depth clear every frame.
- Turning off the depth test breaks the arms hiding their own parts, which is the one thing they
  need.

The arms are never culled. Their mesh bounds are the bind pose, below the eye, and a drawn weapon's
clip lifts the hands out of them. The arms are always beside the eye, so a cull test would save
nothing. For the same reason, texture streaming counts their textures as seen from distance 0, so they
load at full detail.

## Field of view

The install has no first-person field of view OpenSky can read: no such game setting in
`Skyrim.esm`, and no matching key in `Skyrim_Default.ini`. So it is an OpenSky setting. It defaults
to the renderer's 65 degrees, is limited to 30 to 120, and applies to the whole frame, not only the
arms. Vanilla's is a comfort setting, not a lens on the hands. The game program's own default for
the first-person and the world field of view is 80. That is the horizontal angle at 4:3
([reference game](../tools/reference-game.md#field-of-view)), about 64.3 degrees vertical, so
OpenSky's 65 matches it.

## Equipment

The arms are built by the same actor assembly as the body, from the same resolved appearance, placed
on the first-person rig. So a runtime equipment change reaches them with no second resolution.

In the game, only the player's first-person body uses `MOD4` and `MOD5`
([actor records](../formats/actors.md)); other actors never do. Each armour addon picks its model:

| Body | Order |
| --- | --- |
| Male | `MOD4`, else the third-person `MOD2` |
| Female | `MOD5`, else `MOD4`, else `MOD3`, else `MOD2` |

So the iron gauntlets (`IronGlovesAA`, no `MOD4`) are drawn with `Gauntlets_1.nif` on the
first-person skeleton; they are not dropped. The bare hands come from the race skin: `SkinNaked`
uses `NakedHands`, whose `MOD4` is `1stpersonMaleHands_1.nif`. A glove in slot 33 replaces them.

An addon is placed on the first-person body only in the slots of the race's `BOD2` slot list. The
armour still counts as worn in its other slots. `NordRace` `BOD2` is `0x8000025C`: body (32), hands
(33), forearms (34), ring (36), shield (39), and FX01 (61). So a helmet, hair, head, circlet,
amulet, feet, or calves addon is not placed. Whether head parts are ever built in first person is
not confirmed.

```mermaid
flowchart TD
    A[Worn armour addon] --> S{Slot in the race's BOD2?}
    S -- no --> X[Not placed]
    S -- yes --> M{Male?}
    M -- yes --> M4{MOD4?}
    M4 -- yes --> U4[Use MOD4]
    M4 -- no --> U2[Use MOD2]
    M -- no --> F5{MOD5, MOD4, MOD3, MOD2: first one present}
```

OpenSky follows both rules. A part outside the race's `BOD2` slots is left out with the reason
`notInFirstPersonSlots`.
