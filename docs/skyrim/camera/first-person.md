---
type: Game Behaviour
title: First person
description: The first-person arms - a second behavior graph beside the third-person one, how the rig is anchored to the eye, the field of view, and first-person equipment models.
tags: [game, animation, behavior, player, camera]
---

# First person

In first person the player sees the `_1stperson` arms, drawn from the eye and driven by a second
behavior graph. The install ships the first-person set as a peer of the third-person one, not a
variant of it. It has its own `0_master.hkx` under `meshes\actors\character\_1stperson\behaviors\`,
its own 99-bone `skeletonfirst.hkx`, and its own `skeleton.nif`.

## Two graphs

The perspective is the one input that differs. Both vanilla files declare it three times:
`IsFirstPerson` (bool), `i1stPerson` (int) and `fIsFirstPerson` (float). All three are 0 on the
third-person graph and 1 on the first-person one, set at attach and again on every reset.
Transition conditions read them. For example, the first-person `1hm_behavior.hkx` reaches its drawn
weapon idle only through `( iWantBlock == 0 ) && ( i1stPerson == 1 )`. Every other name goes to both
graphs. A miss on either side is counted separately, because the first-person files may spell names
their own way.

The first-person graph plays the clips in `_1stperson\animations\`. They reuse the third-person file
names ([behavior clips](../animation/behavior-clips.md)).

With the weapon sheathed, the first-person idle holds the hands below the view, so nothing of the
arms shows. Drawing the weapon or the fists lifts them into the lower corners, as in the game.

## Anchoring the rig

The first-person skeleton has one bone the third-person skeleton does not: `Camera1st [Cam1]`.
In the install it sits at rig-space `(0, 0, 120.5)` with identity rotation, and it does not move
across a stepped movement cycle. So vanilla's movement graph does not animate it.

The game works the other way round. It places the rig's root at the actor, or at the cart's body
while the player rides one, and reads the eye from `Camera1st`. So a clip that moves `Camera1st` or
`NPC Root`, such as a cart seat clip, moves the view ([camera on a vehicle](vehicle-camera.md)).

Each animation event goes to both graphs of the player, and the first-person graph has its own seat
states and clips. This is where they put `Camera1st`, from the root of the skeleton. The scale
below applies to these numbers.

| Seat | Entering | Seated | Leaving |
| --- | --- | --- | --- |
| Chair, from the front, left, or right | From (0, 0, 120.5) to (0, 26.56, 87.17) in 1.27 s | (0, 26.56, 87.17), still | To the front: back to (0, 0, 120.5) in 1.0 s |
| Bar stool | The clip has no track for the bone | (0, 16.26, 125.62), still | The clip has no track for the bone |
| A seat with the keyword `IsTable` | The clip has no track for the bone | (0, 14.74, 92.38), still | The clip has no track for the bone |

- The seated chair state holds the last frame of `Chair_FrontEnterVar1.hkx`. It does not play
  `chair_frontsit.hkx`. An instant enter goes straight to this state. The quick exits play the exit
  clips at twice their speed.
- Some seats have no state in the first-person graph, such as the Jarl's chair, the snow elf
  prince's chair, and the bar counter. That graph does not know their events and keeps standing, so
  the eye stays at (0, 0, 120.5) from the root. It follows no other bone.

The game makes up no view bob, but on foot it trails the eye behind the body on a damped spring
([the first-person spring](vehicle-camera.md#the-first-person-spring)).

The scale of this skeleton is the smaller of 1 and the player's [full
scale](../actors/actor-resolution.md#the-player). So a small player gets a smaller rig, and a tall
one does not get a larger one. The eye at rest is 120.5 × that scale above the feet:

| Player | Full scale | Eye at rest |
| --- | --- | --- |
| Nord | 1.03 | 120.5 |
| High Elf | 1.08 | 120.5 |
| Male Wood Elf | 0.98 | 118.1 |
| Female Breton | 0.95 | 114.5 |
| Male Vampire Lord | 1.08 | 120.5 |

A newly loaded skeleton starts at scale 1, and a [separate
step](../actors/actor-resolution.md#the-player) sets its scale.

## Depth

The arms sit 15 to 45 units in front of the eye, but the [capsule
radius](../physics/character-shapes.md#size-and-scale) is 18. So a player against a wall has world
geometry nearer than their own hands.

## Field of view

The install has no first-person field of view setting: no such game setting in `Skyrim.esm`, and no
matching key in `Skyrim_Default.ini`. Vanilla's is a comfort setting, not a lens on the hands. The
game program's own default for the first-person and the world field of view is 80. That is the
horizontal angle at 4:3, about 64.3
degrees vertical.

## Equipment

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
