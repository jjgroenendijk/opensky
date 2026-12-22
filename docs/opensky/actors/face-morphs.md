---
type: Subsystem
title: Face morph runtime
description: How named FaceGen expression weights are joined on the CPU, applied before skinning on the GPU, kept safe across frames, and matched in the shadow pass.
tags: [engine, facegen, morph, animation, metal, actor, app-ui]
---

# Face morph runtime

The game's expression rules are on [the Skyrim page](../../skyrim/actors/face-morphs.md).

## Which meshes morph

The face model keeps a "FaceGen head" role after assembly. Only that model gets morphs, never the
body or a weapon. OpenSky joins the race's default head parts with the `NPC_` head parts, drops
duplicate FormIDs, and pairs each head part that has an expression TRI with its face shape.

Face morphs and skeletal animation are separate. Neither owns or resets the other.

## Joining targets on the CPU

When the actor is built, each target is prepared once:

1. Scale every stored position by the target's float scale.
2. Compute base normals from the triangles, weighted by area.
3. Add the target's position changes and compute its normals again.
4. Store the normal change: morphed normal minus base normal.

When a weight changes, the CPU builds one array of changes for all vertices. Each weight is
clamped to 0 to 1, and each active target adds its scaled position and normal change, in a fixed
order. A name that does not exist changes nothing and is counted.

This is done on the CPU on purpose. Weights change at human speed, a few names at a time. The GPU
then reads one ready array per frame. It never has to loop over targets per vertex.

## GPU data

Each vertex change is two `SIMD3<Float>`: position at byte 0, normal at byte 16, 32 bytes in all.
It is buffer 14, vertex attributes 8 and 9.

Morph changes are added before skinning. The TRI changes are in the face's pose before skinning.
Adding them after skinning would not turn them with the actor's pose.

The mesh in the cache stays shared and unchanged. Each actor's placement carries its own change
buffers, and a morph pipeline is chosen for it.

## Frame safety

Each morph buffer has one slot per frame in flight. Just before encoding, the renderer copies the
current changes into the active slot. This happens at most once per frame, covering both the
shadow and scene passes. So the CPU never writes into memory the GPU is still reading.

The morph buffer is part of the draw grouping key. Two actors with the same face mesh but
different expressions are never drawn as one instanced draw.

## Shadows

The shadow pass adds the same changes before skinning. So a mouth cannot move in the picture while
its shadow keeps the rest pose.

## Automatic expressions

OpenSky does not set `CombatShout` either. The player's assembled face runs the same rules as an
NPC's.

OpenSky follows the speaking rules on the Skyrim page, and `openskycli game state social` shows each
speaker's value under `emotions`. After the line, OpenSky lowers the value once per frame. The entry
stays until the next line or the end of the conversation.

OpenSky reads the eye offsets as radians: 0.1 radians is about 6 degrees, a small but
visible drift. Read as degrees they would not show. The pick timer, the sign, and the scale by
`fTrackEyeXY` and `fTrackEyeZ` are OpenSky's reading, not observed in the game.

The automatic weights are uploaded only when they change, so a still face costs nothing.

## Lip sync

A voice line's [lip track](../animation/lip.md) writes the lip layer. It drives the speech targets
and the blink, brow, look, and squint targets of the face, and it turns the head. Its blinks add
to the automatic blinks, clamped like any other weight. When the line ends the lip weights fade
out over 0.15 seconds.

## Settings

The launcher's Graphics page turns blinking, eye movement, dialogue expressions, and
[head tracking](../animation/head-tracking.md) on or off under Characters. Each switch writes one
persisted player setting, so a choice survives a restart.

## Failures

A TRI parse or pairing failure affects only that actor. The actor and its baked head still draw.
Any pair that worked still morphs.
