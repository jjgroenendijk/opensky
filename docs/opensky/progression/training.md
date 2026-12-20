---
type: Subsystem
title: Training
description: How OpenSky prices a training session, applies its experience, and saves the session count.
tags: [engine, progression]
---

# Training

The game's rules for trainers are on [the Skyrim page](../../skyrim/progression/training.md).

OpenSky computes one session as `fTrainingMultCost * tier * b + 50`, from the factors on that
page.

OpenSky multiplies the cost of the next level by the `Mod Skill Use` perk entry point, raises
the skill one level, and keeps at most just under the next level's cost as progress.

The session count is saved in its own `PTRN` chunk ([save format](../formats/save.md)).
