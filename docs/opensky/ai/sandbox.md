---
type: Subsystem
title: Sandbox procedure
description: Which sandbox parameters and settings OpenSky reads.
tags: [engine, ai]
---

# Sandbox procedure

The game's sandbox rules are on [the Skyrim page](../../skyrim/ai/sandbox.md).

## Parameters

OpenSky reads Allow Eating
(position 1), Allow Sleeping (2), Allow Conversation (3), Allow Idle Markers (4), Allow
Sitting (5), Energy (8), and Allow Special Furniture (9). A missing Allow Conversation counts
as on.

## Settings

OpenSky uses the defaults from the Creation Kit wiki table, and a plugin that adds one overrides it.

OpenSky reads only the `fSandbox...` names.

## Game hours

That the durations are game hours is an inference: the wiki gives hours only for meals and
sleep. With game hours, a sandboxing actor stays at a marker for about a minute of real
time, as in the game.
