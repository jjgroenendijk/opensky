---
type: Game Behaviour
title: Pickpocketing
description: How the game rolls a pickpocket take, what a success and a failure do, and where the numbers come from.
tags: [inventory, crime, skills]
---

# Pickpocketing

Activating a living actor while sneaking opens the actor's pockets in the container menu,
instead of starting a conversation. Each item taken from the pockets is one roll. Take All is
refused, because each take needs its own roll.

Sources: UESP [Skyrim:Pickpocket](https://en.uesp.net/wiki/Skyrim:Pickpocket) for the rule, and
the Creation Kit wiki [Category:Settings](https://ck.uesp.net/wiki/Category:Settings) for the
default game settings. The local install's game settings were checked against these defaults.

## Who can be pickpocketed

The race decides the prompt on a living target, with `DATA` flag `0x800000`
([RACE DATA](../formats/race-data.md)):

| The player | The target | Prompt and activation |
| --- | --- | --- |
| Sneaks | Not a teammate, race has the flag | "Pickpocket", opens the pickpocket menu |
| Sneaks | Not a teammate, already caught the player | `sNoPickPocketAgain` |
| Sneaks | Not a teammate, race lacks the flag | No prompt |
| Sneaks | A teammate, or an actor the player commands | As if the player does not sneak |
| Does not sneak | Fights the player | No prompt |
| Does not sneak | Any other, also a hostile one | "Talk", when the actor can talk (race flag `0x200000`, or the setting on the reference, which wins over the race). Else no prompt |

The [prompt of an actor](../world/interaction.md#prompt-of-an-actor) has more cases. What a use
without a prompt does is on the [interaction](../world/interaction.md#the-use-of-an-actor) page.

## The chance

The chance is a percentage. The game reads each `fPickPocket*` game setting from the load order,
with the default below when a plugin does not set it.

| Term | Formula | Defaults |
| --- | --- | --- |
| Thief | (`ActorSkillBase` + thief's Pickpocket) times `ActorSkillMult` | 20, 1 |
| Target | (`TargetSkillBase` + target's Pickpocket) times `TargetSkillMult` | 20, -0.25 |
| Value | `AmountBase` + gold value of everything taken, at least 1, times `AmountMult` | 0, -0.1 |
| Weight | `WeightBase` + weight taken times `WeightMult` | 0, -4 |
| Seen | minus `fPickPocketDetected` when the target has detected the thief | 25 |

The sum goes through the Mod Pickpocket Chance perk entry point, then is clamped between
`fPickPocketMinChance` (0) and `fPickPocketMaxChance` (90). For example, a thief with Pickpocket 15
who takes a 1-weight item from a target with Pickpocket 15 that has not seen them has
35 - 8.75 - 4 = 22.25 percent, less a tenth of the item's value.

The value counts tempering and enchantment. When the thief places an item, only pieces that the
target owns count. With none, the value is 1. The item card does not make this difference.

Arrows, bolts, and lockpicks outside Survival Mode weigh
[-1 each](../items/inventory-equipment.md#items-with-no-weight), so each one adds 4 points. Example:
20 iron arrows of value 1 give +80 for the weight and -2 for the value.

The item card shows the chance for the weight of one piece. For an item with a weight of 0 or
less it uses the value of the whole stack: the 20 arrows show +4 - 2 = +2 on the card.

An equipped item can only be taken with a perk that passes the Can Pickpocket Equipped Item entry
point.

The menu shows the chance for the selected item, "To steal" on the target's side and "To place"
on the player's.

## Perks

| Entry point | Index | Vanilla perk | Effect |
| --- | --- | --- | --- |
| Mod Pickpocket Chance | 56 | `Pickpocket00` to `Pickpocket80`, `Cutpurse`, `ExtraPockets` | Scales the chance, with the item bound as the condition subject |
| Can Pickpocket Equipped Item | 61 | `Misdirection`, `PerfectTouch` | Allows taking an equipped item, under item conditions |
| Should Apply Placed Item | 84 | `Poisoned` | A poison placed in the target's pockets is applied to them instead of left there |

## Placing items

A player item can be placed into the target's pockets. The chance uses the same formula. A
success moves the item; a failure is caught like a failed take. With Poisoned, a placed poison
lands on the target as if it hit them, and the poison is used up.

## Success and failure

A roll from 0 to 100 below the chance succeeds:

- The item moves to the player and is marked stolen.
- Pickpocket gains skill use of `max(1, stack value) ^ fPickpocketSkillUsesCurve` (0.8). The
  stack value is the item's value times the count, or the coins taken. For example, 100 gold
  gives 39.8 ([skill advancement](../progression/skill-advancement.md)).
- The story manager hears an add-item event with the pickpocket method.

- The misc stat "Items Pickpocketed" goes up by one. "Pockets Picked" goes up by one at the first
  success after the pockets open. The wiki lists both stats without saying what they count.

A failed roll moves nothing. The target noticed, so the pockets close, the HUD shows
`sPickpocketFail` ("You've been caught pickpocketing."), and the
[crime](bounty.md) system charges a pickpocket crime. The target is the witness. It
costs the faction's flat `CRVA` pickpocket price (25 in vanilla), not a share of the item's value.

The target then refuses another try for two game days. Activating it while sneaking shows its
name and `sNoPickPocketAgain` (" has already caught you.") instead of opening the pockets.

UESP gives two ways to end the refusal early:

- A guard comes for the crime and the player makes it "go away quietly": a bribe, a Thane's status,
  or paying as "part of the Guild". This forgets every catch charged to that guard's faction (see
  [guard response](guard-response.md)). A paid fine or a jail sentence only unlinks the
  catches, so a later bribe for another crime does not forget them.

- "Casting Harmony will cause all affected targets to 'forget' if they have been pickpocketed
  recently. This does not work with other Pacify spells." No field marks Harmony. In the data,
  Harmony is the vanilla calm effect delivered from self over an area, and Pacify and Calm are
  aimed.

## A failure in the game

The game rolls a whole number from 0 to 99. The try fails when the roll is equal to or above the
chance. Example: a chance of 60 on a target that sees the player drops to 35, so a roll from 35 to
99 fails. A chance of 120 is capped at 90, so a roll from 90 to 99 still fails.

The HUD message shows in every case. Then the game asks whether the target's current package is
the special "warn the pickpocket" package. Nothing in the game makes that package, so this check
never passes in the unmodified game.

```mermaid
flowchart TD
    F[Failed roll] --> W{Target runs the warning package?}
    W -- yes --> X[Nothing more]
    W -- no --> D["Target detects the thief at full strength (100),<br/>the thief detects the target"]
    D --> J{"Player serving a jail sentence, in a faction<br/>with an escape bounty above 0?"}
    J -- yes --> E[Counts as escaping. No pickpocket crime]
    J -- no --> I{No crime test passes?}
    I -- yes --> N[Says its no-crime line. No crime, no fight]
    I -- no --> C["Pickpocket crime, target is the first witness,<br/>says its line, alarm goes out"]
    C --> G{Target is a guard?}
    G -- no --> H[Target attacks]
    G -- yes --> P[Takes the crime and walks to the player]
```

### The no crime test

It passes when one of these holds:

- the target is trespassing at that moment;
- a faction of the target has the flag "do not report crimes against members" (`0x800`), and
  factions added by a script count;
- the target's crime faction ignores pickpocketing (`0x2000`), and the target is not a member of it.

Being the target's friend does not help here.

### The crime

Other actors that detect the thief are added as witnesses. The crime can move to the crime faction
of a witness or a guard. The bounty and its message come only when the thief is the player. The
crime costs the faction's pickpocket price. A faction with no `CRVA` charges 0, and one with the
"use defaults" flag charges 25.

Whether a guard took the crime is decided at once. The mark is set only when an actor that is a
guard handles the alarm, and at this moment only the target can do that. So:

- A target that is not a guard always attacks. This is a normal start of combat, so its confidence
  can still make it flee.
- A guard target takes the crime and gets the package that walks to the player. It does not when
  it is in combat, flees, is unconscious or restrained, or plays in a scene that may not be
  interrupted. `iNumberGuardsCrimeResponse` limits how many guards come. The guard attacks only
  when the player is already an enemy of its faction.
- A guard that hears of the crime later, through the alarm, can still take it. That does not stop
  the first fight.

### Alerted

"Alerted" is a mark on the NPC. While it is set, the NPC counts the player as hostile, whatever its
normal reaction is. A teammate of the player ignores the mark. The first time it is set, the NPC
also looks at its state again at once. It has no timer. It goes when a script or the console stops
the actor's combat or its combat alarm, and when the crime is removed, for example when it is paid.

### The recent theft mark

The thief also gets the [recent theft mark](reports.md#the-recent-theft-mark), so a victim who
comes to take items back attacks and becomes alerted. A theft or failed pickpocket on a later day
clears the mark instead of setting it.
