---
type: Subsystem
title: Survival Mode prompt
description: How OpenSky answers the Survival Mode plugin's question ahead of time from the settings or a launch option, and how the answer stays in step with the plugin.
tags: [engine, settings, scripting]
---

# Survival Mode prompt

OpenSky lets the player answer the Survival Mode question ahead of time, so the question does
not stop a new game or an agent session. When the plugin asks is on
[the Skyrim page](../../skyrim/progression/survival-mode.md).

## Answering ahead of time

Two player settings hold the answer:

- `gameplay.survivalMode`, the Gameplay page's Survival Mode toggle: on or off.
- `opensky.survivalModeAsk`: when on, a new game asks as the plugin does.

Both are off by default, so a new game starts with Survival Mode off and no question. The
launcher's Launch page shows both as checkboxes in its New game group.

`OPENSKY_SURVIVAL_MODE` (`on`, `off`, or `ask`) wins over both settings for one run.
`openskycli game launch --survival-mode` sets it, and its default is `off`
([agent control](../tools/agent-control.md)).

Before the scripts run in each frame, OpenSky reads the globals:

- No answer yet and the answer is on or off: it writes what a press of Yes or No writes. The
  toggle gets the answer, and `Survival_PlayerHasBeenPrompted` gets 1. The plugin's state is
  then the same as if the player had chosen.
- No answer yet and the answer is ask: nothing. The plugin asks at its own moment.
- An answer that differs from the setting: the setting takes the session's answer. This covers
  a Yes in the plugin's question and a save loaded with the mode on.

The plugin starts or stops the mode at its next update, as the question's text promises.

Without the plugin, none of the globals exist, and nothing happens.
