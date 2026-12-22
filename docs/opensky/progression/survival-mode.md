---
type: Subsystem
title: Survival Mode prompt
description: Where OpenSky keeps the answer to the Survival Mode plugin's question, and how a launch option answers it ahead of time.
tags: [engine, settings, scripting]
---

# Survival Mode prompt

When the plugin asks is on [the Skyrim page](../../skyrim/progression/survival-mode.md).

## Where the answer lives

The plugin's globals hold the answer, and the save keeps the globals. So each playthrough has
its own answer, and a new game asks again.

The Gameplay page of the system menu has a Survival Mode row, `gameplay.survivalMode`. The movie
shows the row only while `Survival_ModeCanBeEnabled` equals 1. The row only shows the running game's
answer. Before the scripts run in each frame, the row takes the value of `Survival_ModeToggle`. This
covers a Yes in the plugin's question and a loaded save. When the player changes the row, OpenSky
writes the toggle, and sets `Survival_PlayerHasBeenPrompted` to 1. The settings file never holds the
row's value, and a value in an old file is ignored.

The plugin starts or stops the mode at its next update, as the question's text promises.

## Answering ahead of time

`OPENSKY_SURVIVAL_MODE` (`on`, `off`, or `ask`) answers the question for one run, so it does not
stop an agent session or a benchmark tour. With `on` or `off`, and no answer yet, OpenSky writes
what a press of Yes or No writes. The plugin's state is then the same as if the player had chosen.
`ask`, or no variable, leaves the question to the plugin.

`openskycli game launch --survival-mode` sets it, and its default is `off`
([agent control](../tools/agent-control.md)). `openskycli benchmark` sets `off`.

Without the plugin, none of the globals exist, and nothing happens.
