---
type: Game Behaviour
title: Skills menu
description: The level-up pick, the skill ring, the perk trees, and legendary skills, shown through the game's own levelupmenu.swf and statsmenu.swf movies.
tags: [engine, menus, progression, perks, swf]
---

# Skills menu

The skills menu is where the player spends what [character leveling](../progression/character-leveling.md)
earns: an attribute pick, perk points, and legendary skills. The Quick Stats key opens it
(`/`, controlmap event `Quick Stats`, scan code 0x35).

The game does not let the player leave the level-up page. UESP "Skyrim:Leveling"
(<https://en.uesp.net/wiki/Skyrim:Leveling>) says that leaving with levels still banked needs the
exit button pressed right after a pick is confirmed, in a very small window.

Making a skill legendary asks two questions. The first is `sLegendaryResetConfirm`, set by
`Update.esm`. A yes asks the second one, `sLegendaryResetSecondConfirm` (also set by
`Update.esm`): "Are you sure you want to make this skill Legendary?". Only a yes to both makes
the skill legendary; a no to either goes back to the skills. The buttons of both questions
are `sYesText` and `sCancel`, so the no button reads "Cancel".

The ring follows the order of the Dragonborn altar's skill list in `DLC2MiraakAltarScript`:
the six magic skills, then the six warrior skills, then the six thief skills. Vanilla draws
the constellations in the same order.

## Legendary key

Making a skill legendary uses the Jump key on a keyboard (Space) and the Y button on a gamepad.
`controlmap.txt` has no menu event for it. The gamepad Y button is Jump's own button
(`0x8000`).

## The two movies

`statsmenu.swf` stays up while the menu is open, with the [perk sky](perk-sky.md)
behind it. While a pick is owed, the stats movie is in its `LEVEL_UP` state and
`levelupmenu.swf` is drawn over it on the SWF overlay layer
(overlay movie). After the last pick the overlay
goes and the stats movie returns to `STATS`.

This is the game's layering. The stats movie has code for the level-up state: it places
the perk names under `MaxPerkNameHeightLevelMode` and hides `AddPerkButtonInstance`
(read from the movie's action list). So the game keeps the stats movie up
under the level-up pick.

### levelupmenu.swf

- `InitExtensions` adds the press listeners of `HealthButton`, `MagickaButton`, and
  `StaminaButton` under `/LevelUpMenu_mc`.
- A pressed button calls `GameDelegate.call("addHealth")`, `addMagicka`, or `addStamina`
  with no arguments, then `PlaySound("UIMenuOK")`.

### The two questions

Both questions are the game's own message boxes over the menu, not part of the movie.

| Choice | Question | Buttons |
| --- | --- | --- |
| A perk | `sStatsPerkConfirm`: "Are you sure you want this perk?" | `sOk` "Ok", `sCancel` "Cancel" |
| A level-up attribute | `sConfirmAttribute`: "Increase %s?", with Health, Magicka, or Stamina | `sOk`, `sCancel` |

An attribute pick in the game:

```mermaid
sequenceDiagram
    participant P as Player
    participant M as Movie
    participant E as Engine
    P->>M: picks Health, Magicka, or Stamina
    M->>E: addHealth, addMagicka, or addStamina
    M->>P: UIMenuOK sound
    E->>P: message box sConfirmAttribute "Increase %s?"
    Note over M,E: more picks are ignored while the box is open
    alt Ok
        E->>E: apply the attribute
    else Cancel
        E->>M: stay on the level-up page
    end
```

### statsmenu.swf

The `StatsMenu` class registers these `GameDelegate` callbacks in `InitExtensions`:
`SetDescriptionCard`, `SetPlayerInfo`, `UpdateSkillList`, `SetDirection`, `HideRing`,
`SetStatsMode`, `SetPerkCount`, and `ShowLegendaryButtonHint`.

| Call | Arguments |
| --- | --- |
| `SetPlayerInfo` | name, level, level meter (0 to 100), race, then current, maximum, and colour for magicka, health, and stamina |
| `SetDescriptionCard` | perk mode, name, meter, description, requirement, skill level, skill name, legendary count |
| `SetStatsMode` | `true` for the stats page, `false` for the level-up state; perk points |
| `SetDirection` | ring angle: position times `SKILL_ANGLE` (20) |
| `UpdateSkillList` | whether to capitalise names; reads `StatsMenu.SkillStatsA` |

A perk with several ranks, of which the player owns some, shows the owned rank's description,
then a line with `sStatsNextRank` ("Next Rank:") and the next rank's description. A perk with no
rank owned, or every rank owned, shows one description.

The game fills two arrays on the class before it calls the movie:

- `SkillStatsA`: five values per skill: level, name, meter (0 to 100), colour, legendary
  count.
- `PerkNamesA`: three values per perk: HTML name, x, and y, each 0 to 1 of the stage.

`SetStatsMode` was read from the disassembly: `abStats` true selects `STATS`, false
selects `LEVEL_UP`. A colour argument is an HTML colour string; `undefined` leaves the
text white.

### The perk sky

Vanilla draws the perk stars, their lines, and the sky behind the ring in 3D, outside the movie. The
movie places each perk name where its star lands on screen. The game's own clock drives the opening
camera move, not the movie ([camera](perk-sky.md#camera)).

## Legendary skills and the Dragonborn altar

Both clear one skill's tree and refund one perk point per owned rank:

| | Legendary skill | Dragonborn altar |
| --- | --- | --- |
| Needs | the skill's base at 100 | one dragon soul and at least one perk in the tree |
| Skill afterwards | `fLegendarySkillResetValue`, else 15; its progress is cleared | unchanged |
| Counted | the skill's legendary count goes up by one | nothing |

Sources: UESP "Skyrim:Skills" for legendary skills. `DLC2MiraakAltarScript` in the install
for the altar: it reads `DragonSouls`, refuses a tree with no perks, removes each perk of the
`DLC2Perks<Skill>` list, and refunds with `Game.AddPerkPoints`. Skyrim.esm has no
`fLegendarySkillResetValue` record, so the fallback of 15 applies to a vanilla install.
