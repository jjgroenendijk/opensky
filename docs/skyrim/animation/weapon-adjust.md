---
type: Game Behaviour
title: Weapon adjust and the bow string
description: How the actor's weight and its armour move the sheathed weapons, and how a bow bends with a behaviour graph of its own.
tags: [engine, animation, actors, items]
---

# Weapon adjust and the bow string

## The weapon adjust value

Thick armour and a heavy body push the sheathed weapons outward. One number does this, the graph
variable `weapAdj`. The game works it out each time it builds the worn models:

```text
weapAdj = clamp(actor weight / 100 x 0.5 + sum of the worn addons, 0, 1)
```

The value of an addon is in [`ARMA DNAM`](../formats/armor.md). The addons add up **once for each
body slot**, not once for each addon. A slot counts when the addon covers it and the worn `ARMO`
covers it too.

Example: `ArmorIronCuirass` covers slot 32 only. Its addon covers 32, 34, and 38, with the value
0.2. It adds 0.2. An actor of weight 100 in that cuirass has 0.7.

Two vanilla addons count more than once: `dunWaywardPassGhostCuirassAA` in 4 slots and
`DLC2MiraakSkinHiderAA` in 5. The vanilla values go from -4 to 3.

## What it moves

`BSOffsetAnimationGenerator` picks the time in an additive clip from the value. The clip is
`weaponadjustment.hkx`, one for each sex. It has 101 frames. Value 0 is its second frame, and value
1 its end.

The clip moves seven bones, and turns none of them. All seven carry sheathed gear. The hand bones
are not among them, so a drawn weapon does not move. The bones move whether the weapon is drawn or
not. This is the movement at value 1, in units of the parent bone:

| Bone | Male x, y, z | Female x, y, z |
| --- | --- | --- |
| `WeaponSword` | -3.71, 0.27, 0.80 | the same |
| `WeaponDagger` | -4.08, 3.78, 0.55 | the same |
| `WeaponAxe` | 2.77, 2.11, 0.27 | the same |
| `WeaponMace` | 4.06, 0.10, 0.38 | the same |
| `WeaponBack` | 0, -6.95, 0.39 | 0, -4.20, 0.40 |
| `WeaponBow`, `Quiver` | 0, -6.53, 0.19 | 0, -4.20, 0.40 |

The movement grows in a straight line with the value. One bone differs: the male `WeaponBack` is at
y -0.54 already with the value 0. The first-person graph has the same step with a clip of its own.

`weapAdj` also drives the [body-weight layer](behavior-clips.md#body-weight-layer).

## The bow string

A bow has a small skeleton of its own: `Bow_MidBone`, two `Bow_LoBone`, two `Bow_UpBone`,
`Bow_StringBone1`, and `Bow_StringBone2`. Turning these bones bends the limbs and the string. No
bone follows the hand or the arrow.

The bow also has its own behaviour graph, `bowbehavior.hkx`, named by the model. It is linked to the
graph of the actor when the model is built at the equip, drawn or not, and the link ends with the
model. The player's first-person and third-person bow models are both linked. A bow on the ground
has no actor, so it rests.

Each event sent to the graph of the actor, and each event that graph raises, goes on to the graph of
the bow in the same step. A name that the graph lacks does nothing, and nothing goes back.

| Event | What the bow does |
| --- | --- |
| `BowDraw` | Plays `Bow_DrawLight` from 0 s. The string is still straight |
| `bowDrawStart` | Plays the same clip from 0.8 s, where the string starts to bend. It ends at 1.667 s |
| `BowDrawOut` | Holds `Bow_IdleDrawn`, the full bend |
| `BowRelease` | Plays `Bow_Release`, 0.8 s. The string is straight again almost at once |
| `BowReleaseOut`, `bowReset` | Rests |

Every change is instant, with no blend. `BowDrawDraugr` uses the heavy draw clip in the same way,
its first part at speed 1.3. The vanilla graph of the actor sends `BowDraw` at `bowAttackStart` and
`BowRelease` at `attackRelease`. A bound bow has a second layer that plays its start effect and then
its loop.

The speed of the pull is `weaponSpeedMult`. It is the speed of the weapon record when the model is
built, and each frame the value of the actor is written to it. How long the player holds the draw
does not move the bones.

## The crossbow

The crossbow has a graph too, `crossbowbehavior.hkx`. It starts cocked.

| Event | What the crossbow does |
| --- | --- |
| `BowRelease`, or `BowReleaseFast` at speed 1.3 | Plays the release, then holds the cocked pose |
| `Reload`, or `ReloadFast` at speed 1.3 | Plays the reload, then holds the cocked pose |
| `reloadOut`, `attackStop`, `bowReset`, `BowDraw` | Holds the cocked pose |

The vanilla graph of the actor sends `BowDraw` at `crossbowAttackStart`, `BowRelease` and then
`attackStop` at `attackRelease`, `Reload` at `reloadStart`, and `bowReset` at the unequip.

## Where the bow hangs

The model hangs from one bone, by the same rule in first and third person:

| State | Bow | Crossbow |
| --- | --- | --- |
| Sheathed | `WeaponBow` | `WeaponBow` |
| Drawn | `Shield`, in the left hand | `Weapon`, in the right hand |

It moves to the hand at the `weaponDraw` mark of the clip, 0.533 s into the draw of a bow. It moves
back at the `weaponSheathe` mark, at 0.667 s. An arrow or bolt in the hand is removed then.
