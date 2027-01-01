---
type: Game Behaviour
title: Crime alarms from scripts
description: What SendAssaultAlarm, SendTrespassAlarm and SendStealAlarm record, which faction they
  charge, who must detect the player, and what the actor does next.
tags: [engine, crime, factions, papyrus]
---

# Crime alarms from scripts

A script can report a crime that did not happen in play. Four Papyrus functions do this. Each makes
a normal crime, with its [witnesses, alarm and 30 s wait](reports.md), and a [bounty
notice](bounty.md#the-notice).

Words used on this page:

- A **High actor** has full AI processing ([process levels](../ai/ai-process-levels.md)).
- An actor **cares about** a faction when that is its own crime faction, or is in the shared crime
  list of its own crime faction.
- Its **own crime faction** is the one a script set on it, else the `CRIF` of its record. A
  commanded actor has none.

| | `SendAssaultAlarm` | `SendTrespassAlarm` | `SendStealAlarm` |
| --- | --- | --- | --- |
| The victim | The actor | The actor | The owner of the object |
| Needs somebody that detects the player | Yes | No | Yes |
| The actor then fights the player | Yes | No | No |
| The alarm looks for doors from | The actor | The player | The thief |
| Statistic | "Assaults", when reported | `[unknown]` | "Horses Stolen", for a horse |

The [alarm](reports.md#the-alarm) is always heard within 4,000 units of the player. The actor in the
last row of the table matters only for hearers behind a load door.

With crime reporting off for the player, none of them makes a crime.

## `Actor.SendAssaultAlarm`

The crime is an assault on the actor by the player. No blow is needed.

```mermaid
flowchart TD
    A[The script calls it] --> B{Can the crime be made?}
    B -- no --> F
    B -- yes --> C[The actor says its Assault line.<br/>The assault story event is sent]
    C --> D{Does a caring witness or the<br/>actor itself detect the player?}
    D -- no --> F
    D -- yes --> E[Gold, notice, alarm, statistic,<br/>and the actor is angry]
    E --> F{Is the actor a guard?}
    F -- no --> G[It is ordered to fight the player]
    F -- yes --> H[It gets no order]
```

**No crime is made** when one of these holds:

- the actor has no AI process;
- the player counts as a guard;
- the actor is already hostile to the player by the [hostility test](reports.md#the-hostility-test);
- the actor is in a kill move;
- the actor and the player are both in a faction with the Special Combat flag;
- a faction of the actor has `doNotReportCrimesAgainstMembers`, or its crime faction has
  `ignoreAssault` and the actor is no member of that faction. In this case the actor still becomes
  angry when it detects the player.

**The crime is reported** when one of these holds:

- a witness detects the player, is not hostile to the actor, and cares about the crime faction;
- the actor is alive, High, and detects the player.

A dead actor can be the victim, but it cannot report the crime. A teammate can be the victim too.

**The faction that is charged.** The faction of the place is never used.

1. The crime starts with the actor's own crime faction.
2. A witness can replace it. It must detect the player, not be hostile to the actor, and care about
   the actor's crime faction. Its own crime faction must be another one, with an assault price that
   is not 0.
3. Each guard that fits replaces the faction, so the last one in the list wins. Without such a
   guard, the first other witness that fits wins.
4. When there is still no faction, the [owner of the actor's own reference](bounty.md#the-crimes)
   gives it.
5. Else no gold is charged. The statistic still goes up.

**What each step does:**

- The actor says the line only when it is alive and has a crime faction. It says it also when nobody
  reports the crime.
- The assault story event (`ASSU`) is not sent for an actor whose record has the "simple actor"
  flag.
- A caring witness can report the assault on a dead actor. The alarm then spreads from the body.
  `[likely]`
- Every High actor that detects the player joins the witness list, also when it does not care about
  the faction.

**The fight.** The order to fight comes after the crime step, also when that step made no crime. So
an actor that did not detect the player fights too. An actor does not start when it is a guard, has
no AI process, is unconscious or restrained, or is a teammate of the player. At most 20 actors fight
the player this way.

A guard normally fights too. A reported assault makes its faction
[seek the arrest](violent-crimes.md#when-guards-seek-the-arrest), and a guard of that faction that
detects the player attacks at once.

## `Faction.SendAssaultAlarm`

The game looks for a member of the faction, and then does the same as `Actor.SendAssaultAlarm` with
it. It takes the **first** High actor of its list that:

- is alive and not unconscious;
- has a rank of 0 or more in the faction;
- detects the player;
- is less than 10,000 units from the player.

It is not the nearest member. The faction of the call only chooses the member. The member's own
crime faction is charged. Without a member no crime is made, and the script log says "No nearby NPC
found to sound alarm, alarm aborted."

Example: a vampire feeds on a sleeper in Whiterun while a bystander looks on. The quest script calls
this function on the sleeper's crime faction. The first member that detects the player counts as
attacked, the bounty goes up by 40, and the member starts to fight.

## `Actor.SendTrespassAlarm`

| Criminal | Result |
| --- | --- |
| None | A script error |
| The player | The crime is made |
| A teammate of the player | The crime is made in the player's name |
| Any other NPC | Nothing |

The game does not test whether the player trespasses, or whether the actor is dead, hostile or a
child. Nobody needs to detect the player, because the actor "caught" the player.

- The actor's own crime faction is charged its trespass price. Without one, the owner of its
  reference gives the faction. A witness never changes it.
- For an actor whose record has more copies, the game reads the first High copy. When no copy is
  High, no gold is added and no notice shows.
- All High actors that [can be a witness](reports.md#witnesses) join the list, without a detection
  test. At its next update, a witness gets the Alarm package only when it detects the player and
  cares about the faction.
- The actor that calls joins by the same test. So it is not on the list when it is dead, unconscious
  or a teammate. When it is on the list, it stays there as long as it lives, also when it does not
  detect the player. So the crime normally becomes final.
- A witness that detects only the actor that calls can
  [start a fight](violent-crimes.md#what-it-does).
- The trespass story event (`TRES`) is sent each time, also without gold.

## `ObjectReference.SendStealAlarm`

| Thief | Result |
| --- | --- |
| None | A script error |
| The player | The crime is made |
| A teammate of the player | The player is charged |
| Any other NPC | Nothing |

The game does not test whether the thief may take the object. The normal owner of the object is
used, and the [victim](theft.md#the-victim) is found as for any theft.

- The value is the base value times the stack count, and 1 when that is 0. A horse uses
  `iCrimeGoldStealHorse`. The gold is the value times the steal multiplier, and at least 1.
- Gold, notice and alarm need the victim or a caring witness to detect the thief. A victim counts
  only when it is alive and High.
- Without an owner, a victim, or anybody that detects the thief, the value goes into the
  ["stolen, no crime known" total](theft.md#stolen-but-not-known).
- The faction is [chosen as for a theft](theft.md#the-faction-that-is-charged).
