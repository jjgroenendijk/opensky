---
type: Game Behaviour
title: Head part assembly
description: The game's baked FaceGen head and the INI switches for its morphs.
tags: [engine, actor, facegen, app-ui]
---

# Head part assembly

The game ships one baked FaceGen head per NPC: a single mesh with the face, hair, brows,
and eyes merged. The head can also be built from its parts, the `HDPT` records ([Head parts](../formats/head-parts.md)).

In the game the race morph and the chargen morph each have their own INI switch, both on by
default, and a third switch, off by default, turns off all morphs. No shipped INI changes them.
