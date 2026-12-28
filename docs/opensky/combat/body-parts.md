---
type: Subsystem
title: Body part data in OpenSky
description: How OpenSky checks BPTD node names, finds the part a hit strikes, and sprays blood.
tags: [format, plugin, actor]
---

# Body part data in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/body-parts.md).

## Skeleton nodes

OpenSky checks each `BPNN` name against the string table of a skeleton mesh, without case, as a
hit or a miss. A miss is reported, never a crash.

## The struck part

OpenSky finds the struck part from the hit bodies of the target's ragdoll, posed where the
animation holds them:

1. A swing or bash takes the point of the attacker's `Weapon` node, or of its `Shield` node when the
   left hand strikes. In a dual strike each hit frame uses the hand it names. An arrow uses the
   point it touched.
2. The closest hit body is the one whose shape is nearest that point. A body with part number 0, or
   without one, is left out.
3. The walk goes from that body's bone up to the root. The first bone that a part of the `BPTD`
   names gives the part.

Example: a sword ends next to the left hand of a guard. No part names `NPC L Hand`, so the walk goes
up the arm to the spine, and the hit strikes the torso.

An arrow that strikes a part with an actor value damages that value, after the attacker's
`Adjust Limb Damage` perks. A swing never does. Vanilla parts have no actor value, so only a mod
shows this.

## Blood around a hit

A hit may spray one decal on a nearby surface. The player's hit starts it at the point the swing
touched, and an NPC's blow 32 units from the middle of its target, on the attacker's side. The
middle is that of the actor's capsule. The spray runs from the attacker's middle to the target's, or
to the point an arrow touched.

A mark a projectile leaves shows no decal and plays no sound past `fGunParticleCameraDistance` from
the camera. Its model still shows.

In a complex scene the [distance limit of blood](../../skyrim/formats/body-parts.md#blood-around-a-hit)
is in `ComplexSceneRules`. A cell build counts the references of the "Complex Scene Object", and
each frame adds up the counts of the loaded cells. `game debug complexscene <value>` changes the
count of the next frame, because a command runs between two frames.

The [slow frame rules](../../skyrim/formats/body-parts.md#blood-on-a-slow-frame) are in
`SlowFrameRules`. The frame time is read before the frame's steps run, so a blow and a shot in one
frame use the same time. OpenSky has no process levels: every loaded actor counts as near the player.
The bounds of an actor are a sphere around the middle of its capsule, as wide as the capsule is
high.
