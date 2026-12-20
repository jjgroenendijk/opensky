---
type: Game Behaviour
title: Survival Mode prompt
description: When the Survival Mode plugin asks its question and which globals hold the answer.
tags: [engine, settings, scripting]
---

# Survival Mode prompt

The Creation Club plugin `ccQDRSSE001-SurvivalMode.esl` asks the player once whether to turn
Survival Mode on.

## When the plugin asks

The game does not ask. The plugin's quest script `Survival_MainScript` asks. Its rules, read
from the compiled script in the plugin's archive:

1. `OnInit` registers for an update in 5 seconds. Each `OnUpdate` registers the next one.
2. Each update calls `PromptToStartSurvivalMode`. It shows the message `Survival_StartPrompt`
   only while the global `Survival_PlayerHasBeenPrompted` is 0 and `ModeCanBeEnabled()` is true.
3. `ModeCanBeEnabled()` is true when the quest `MQ101` is completed, or when
   `Game.IsFightingControlsEnabled()` is true and the player is not in an interior. It writes the
   result to `Survival_ModeCanBeEnabled`.
4. Button 0 (Yes) sets `Survival_ModeToggle` to 1. Either button then sets
   `Survival_PlayerHasBeenPrompted` to 1.
5. The same update starts the mode when `Survival_ModeToggle` is 1 and the mode may be enabled,
   and stops it when the toggle is 0. `Survival_ModeEnabled` says whether it runs.

So in a vanilla new game the question comes after the opening, the first time the player is
outdoors with fighting controls on. A start in an exterior cell, or a teleport out of the
opening, meets the rule at once, so the question comes within 5 seconds. This is the plugin's
own rule.

The plugin's Default Objects name three of the globals:

| Tag | Name in the Creation Kit | Global |
| --- | --- | --- |
| `SRVT` | Survival Mode - Toggle | `Survival_ModeToggle` |
| `SRVE` | Survival Mode - Enabled | `Survival_ModeEnabled` |
| `SRVS` | Survival Mode - Show Option | `Survival_ModeCanBeEnabled` |

Source: the plugin's `DOBJ` and `GLOB` records and `survival_mainscript.pex`, read from the
user's install. The tag names come from the `DOBJ` tag list in xEdit.
