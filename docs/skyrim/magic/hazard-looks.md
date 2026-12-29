---
type: Game Behaviour
title: Hazard looks
description: How a live hazard turns, shows its model, light, and particles, plays its sound, and ends.
tags: [engine, magic, effects]
---

# Hazard looks

The fields of the record and the rules that place a hazard are on
[hazard records](../formats/hazards.md). The rules here hold for a placed `PHZD` and for a hazard
made at run time.

## The start

The hazard loads its model. In the first update with a model, in an attached cell, these steps run
in order: drop to the ground (flag `0x10`), add the model with its add-on nodes, make the light, start
the sound. Its age and its target timer start then.

The model has its own size: the hazard radius never changes it. A run-time hazard has scale 1, and a
placed one has its `XSCL`.

Shared particles are born at the [add-on nodes](../formats/nif-extra-data.md#add-on-nodes) of the
model when it has `BSXFlags` bit 4. All 11 vanilla hazard models with such nodes have it.
`FXFire01New.nif` has no visible shape at all: its flames and its smoke come from nodes 24 and 25.

## The rotation

A placed hazard has the rotation of its reference. A run-time hazard has rotation 0, 0, 0. With
flag `0x04`, align to impact normal, it turns when its maker gives a normal:

| Maker | Normal | Result |
| --- | --- | --- |
| Projectile impact | The surface's | Model Z along the normal |
| Clairvoyance trail | The surface's, and the path | Z along the normal, Y along the path, made flat to the surface |
| Explosion, Spawn Hazard, `PlaceAtMe` | None | Rotation 0, 0, 0 |

There is no random turn, and the hazard stands on the hit point itself. For an impact with the unit
normal n = (x, y, z):

1. Take the part of n with the smallest size. On equal sizes X wins, then Y.
2. Take a helper: for X (0, -z, y), for Y (-z, 0, x), for Z (-y, x, 0).
3. Model Y = helper x n, made length 1. Model X = model Y x n. Model Z = n.

Example: on a flat floor, n = (0, 0, 1), model X points along world Y and model Y along world -X.

## The light

The `LIGH` is a point light on the model node `AttachLight`, or on the root without that node. It
follows the node. It has its full level at once, with no fade in. A light that is off by default makes
none, and `XSCL` does not change its radius.

## The sound

The `SNDR` starts once, after the light, and follows the hazard. It stops at once when the end begins,
or when the hazard is disabled. It has no fade.

## The end

The end begins when the age is above the lifetime, when the count limit takes the oldest hazard,
when the Clairvoyance effect ends, or when the [Spawn Hazard](world-effects.md#spawn-hazard) effect
ends early. The detach of its cell also begins the end of a run-time hazard with a limited
lifetime. All hazards of one Clairvoyance trail begin their end together. A hazard updates only in
an attached cell, so the player does not see that end.

```mermaid
stateDiagram-v2
  [*] --> Live
  Live --> Ending: end begins, and the graph of the model takes StopEffect
  Live --> [*]: end begins without such a graph, EndAnim, or disabled
  Ending --> [*]: EndAnim, or 3.0 s
```

In `Ending` the spell is no longer given. The light level falls by 0.1 in each update, not per second,
and the light goes at 0. Example: a fade of 2.5 takes 25 updates.

At the end the whole model goes at once, with its own particle systems. Shared particles that already
live fly on until their own end. The sequences are the graph's: `BeginLoopEnd` plays `mBegin`, loops
`mLoop`, and plays `mEnd` on `StopEffect`. A hazard that ends during `mBegin` goes at once.

| Model | Seconds in `Ending` |
| --- | --- |
| `FXFire01New`, `FXFire02New`, `FXFireOilHazard`, `IceHazard01`, `FXPoisonGaswithONOFF` | None |
| `FireWallFX01`, `ShockWallFX01` | 0.7 |
| `FrostBarrier01` | 0.97 |
| `BlizzardHazard` | 2.1 |
| `TurnUndeadHazard`, `HealingHazard`, `StormHazard` | 3.0, their sequence is cut |
