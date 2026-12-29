---
type: Game Behaviour
title: Magic menu
description: What the magic menu movie reads: the tabs, the item card fields for a spell, a shout, and
  an active effect, and how the effect text is built.
tags: [engine, magic, effects, actors, alchemy]
---

# Magic menu

## Magic menu

The magic menu (`Interface\magicmenu.swf`) uses the same list clips as the inventory movie
(`/Menu_mc/InventoryLists_mc`), filled through `EntriesA` as the
[inventory menu](inventory-menu.md#list-data) does. The first tab holds every known
spell and power. An ability or a disease is not listed, so it cannot be readied; it shows only
under the effects on the player. The other tabs follow in this order: the five schools
(Alteration, Illusion, Destruction, Conjuration, Restoration), shouts, powers, and the effects on
the player. A spell
goes under the school of its costliest effect, and a lesser power goes under powers. A tab
with nothing in it is left out. The titles are string settings, because
`interface\translate_english.txt` has no `$` key for them: `sAlteration` to `sRestoration`,
`sShouts`, `sPowers`, and `sActiveEffects`. Accept, or the movie's `ItemSelect`, readies the
spell and names no hand. A spell for either hand then goes to the left hand, except when the left
hand is filled and the right hand is empty ([which hand](../items/hands.md)). The left mouse button
(`RightEquip`) always means the right hand. The X key, or the right mouse button (`LeftEquip`),
means the left hand. A spell that is already in the chosen hand is taken off there. So Accept on a
spell in the left hand, with an empty right hand, puts it into both hands
([readied spells](../items/hands.md#spells)).

Each tab row carries a `flag` and `bDontHide`, as the inventory's do, because a tab with a `flag` of
0 draws as a divider. The movie opens with its item panel hidden; `ShowItemsList` opens it, as for
the inventory ([inventory navigation](inventory-menu.md#navigation)). Without all of these, the menu
shows an empty list.

The selected spell's card goes to the movie's `UpdateItemCardInfo` callback. These are the
fields the movie's item card reads for a spell:

| Field | Value |
| --- | --- |
| `type` | 7 (`ICT_SPELL`), or 13 (`ICT_SPELL_DEFAULT`) for a power or lesser power |
| `name` | The spell's name |
| `effects` | The spell's description, or each shown effect's description (see below) |
| `spellCost` | Magicka per cast, after the player's skill and perks; a spell only |
| `castTime` | 0 for a concentration spell, else 1 |
| `castLevel` | The level of the costliest effect, from its Minimum Skill Level |

The level names come from `sNoviceDisplayName`, `sApprenticeDisplayName`,
`sJourneymanDisplayName`, `sExpertDisplayName`, and `sMasterDisplayName`: below 25 is
Novice, below 50 Apprentice, and so on to Master at 100. The CK wiki's Magic Effect page says
the Minimum Skill Level "governs which level the spell will display as in the user interface"
(<https://ck.uesp.net/wiki/Magic_Effect>).

A shout row sends `type` 10 (`ICT_SHOUT`). The movie goes to its `Shouts_reg` frame and reads
these fields:

| Field | Value |
| --- | --- |
| `word0` to `word2` | Each word in the player's language, the word's `TNAM`, such as "Force" |
| `dragonWord0` to `dragonWord2` | Each word in dragon letters, the word's `FULL`, such as "Fus" |
| `unlocked0` to `unlocked2` | Whether the player unlocked the word |
| `effects` | The shout's `DESC` |
| `spellCost` | The recharge in seconds, shown under `$RECHARGE` |

The movie also reads `soulSpent` on the card it last got: when it is true, the last unlocked word
plays its `Learn` animation.

An active effect row sends `type` 11 (`ICT_ACTIVE_EFFECT`). The movie goes to its
`ActiveEffects` frame and shows `effects` and `timeRemaining`. `effects` is the effect's
description, filled with its running magnitude and duration as a spell's is. `timeRemaining` is
the whole seconds left. The movie shows it in hours over 3600, in minutes over 60, and else in
seconds (`$hour`, `$min`, `$secs`). An effect with no end sends 0, and the movie hides the time.

The `effects` text is the spell's own `DESC` when it has one. Otherwise it is the `DNAM`
description of each effect, joined with spaces. The CK wiki's Magic Effect page gives the
rules (<https://ck.uesp.net/wiki/Magic_Effect>): an item's description overrides the effect
descriptions, and an effect's description fills these tags:

| Tag | Shows |
| --- | --- |
| `<mag>` | The magnitude; nothing when the effect is flagged No Magnitude |
| `<dur>` | The duration; nothing when it is flagged No Duration |
| `<area>` | The area; nothing when it is flagged No Area |
| `<global=EditorID>` | The global's value; nothing when there is no such global |
| Any other `<tag>` | The tag's name, cut at the first `.` or `=` |

Tag names ignore upper and lower case.

For example, `Heals <mag> points over <dur> s.` on a 10-point, 1-second entry reads
`Heals 10 points over 1 s.`. The magnitude and duration are the values after the player's
Mod Spell Magnitude and Mod Spell Duration perks, because the player is the caster.

Every number is a whole number: the part after the point is cut off, not rounded, so 7.9 shows as
7. This holds for `<global=...>` too, so a global of 12.7 shows 12. Some actor values are kept as
a fraction. For these the magnitude is multiplied by 100 first.

Every tag that is filled in gets the same markup around the number only: font
`$EverywhereMediumFont`, size 20, colour white (`#FFFFFF`). This holds for magnitude, duration,
area, `<global=...>`, and any unknown tag. The font is the medium one, not the bold one. The rest
of the text keeps the style of the movie's field. In the text made for an effect without a
description, only the magnitude has this markup.

An effect shows only when the effect is not flagged Hide in UI and the entry's conditions
hold for the player, so a perk's extra effect shows only with the perk. An effect with no
description shows its name and magnitude.

The movie picks the cost layout from `castTime`. When it is 0, the movie goes to its
`Magic_time_label` frame and writes the cost into `MagicCostTimeValue`, the per-second
cost field. Any other value goes to `Magic_reg` and `MagicCostValue`. So a concentration
spell sends 0, and any other spell sends 1.

## Refused rows

Readying a spell shows no notice. A greyed row, or any shout while the player shouts, is refused:

| Row | Notice | Sound |
| --- | --- | --- |
| Greyed spell | Why it cannot be cast now, such as `sMagicCastInsufficientMagicka` or `sMagicCastPowerUsed` | The cancel sound |
| Shout, while the player shouts | `sFailShouting` | None |

A hotkey or the favourites menu does nothing for a shout while the player shouts, and shows no
notice.
