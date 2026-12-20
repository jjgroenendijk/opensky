---
type: Game Behaviour
title: How the game writes and backs up a save
description: How SkyrimSE.exe writes a .ess save - the temporary file, the rename, and the number of
  backup copies.
tags: [save, backup, ess]
---

# How the game writes and backs up a save

A clean-room read of `SkyrimSE.exe`, 2026-11-15, found that the game writes `<name>.ess.tmp`,
then renames each `<name>.ess` copy one `.bak` older, and then renames the new file into
place. Its default count is 1.
