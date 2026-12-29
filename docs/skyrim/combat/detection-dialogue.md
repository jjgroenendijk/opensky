---
type: Game Behaviour
title: Combat detection dialogue
description: When NPCs in a fight say their detection lines, such as when they lose or find a target, who speaks, and the waits between lines.
tags: [engine, dialogue, combat, detection, ai]
---

# Combat detection dialogue

During a fight, NPCs bark short lines about what they detect, for example when they lose a
target or find it again. Each line is a dialogue topic of the
detection category. The subtype says when it fits.

| Subtype | Number |
| --- | --- |
| AlertIdle | 55 |
| LostIdle | 56 |
| NormalToAlert | 57 |
| AlertToCombat | 58 |
| NormalToCombat | 59 |
| AlertToNormal | 60 |
| CombatToNormal | 61 |
| CombatToLost | 62 |
| LostToNormal | 63 |
| LostToCombat | 64 |
| DetectFriendDie | 65 |

All values below are the ones that apply in play. Where `Skyrim.esm` overrides the program's
built-in default, the page gives the plugin value.

## When a line may be spoken

Every subtype except DetectFriendDie passes the same gate:

- Dialogue is allowed at all.
- The speaker can speak combat lines and is not already in a speech state that blocks it.
- The speaker is within hearing range of the camera.
- The wait for this subtype has run out. The waits are kept per combat group and per subtype:
  - AlertIdle and LostIdle: a random time from 10 to 25 seconds.
  - Every other subtype: a random time from 1 to 3 seconds.
- The wait starts only when a line was found and spoken.

## A group's record of a target

Each combat group keeps a record of each target. The record is in one of four states:

| State | When |
| --- | --- |
| Normal | No combat |
| Alert | In combat, but the target is not fully detected, or it is unseen and has no lost time |
| Combat | The target is seen: its stealth points are 0, its detection level is above 0, and it is not marked unseen |
| Lost | A lost time is set |

## Which line each change speaks

```mermaid
stateDiagram-v2
    [*] --> Normal
    Normal --> Combat: combat starts, target fully detected / NormalToCombat
    Normal --> Alert: combat starts, target not fully detected / NormalToAlert
    Combat --> Lost: group loses the target and starts to search / CombatToLost
    Alert --> Combat: searching group detects the target / AlertToCombat
    Lost --> Combat: searching group detects the target / LostToCombat
    Alert --> Alert: search update / AlertIdle
    Lost --> Lost: search update / LostIdle
    Alert --> Normal: group drops its last target / AlertToNormal
    Lost --> Normal: group drops its last target / LostToNormal
    Combat --> Normal: target died, nobody searching / CombatToNormal
```

Who speaks each line:

- NormalToCombat and NormalToAlert: the actor whose combat starts for the first time, about its
  combat target.
- CombatToLost: a member near the target's last known position. The idle waits are rolled at
  this moment.
- AlertToCombat and LostToCombat: a member that detects the target again. The player never says
  it.
- AlertIdle and LostIdle: on each search update, every second, one member, never the player, about
  its own combat target. The members who are not the player and who pass a combat-state check
  are collected, and one is picked at random, each with the same chance. LostIdle when the
  group's record of that target is Lost, else AlertIdle, also when there is no record.
- AlertToNormal and LostToNormal: the member nearest the target's position, or else the member
  nearest the player. LostToNormal when the record was Lost, else AlertToNormal.
- CombatToNormal: an actor whose combat target becomes nothing, while its old target is dead or
  dying and the group is not searching. The topic is about the dead target.

## When a group drops a target

The first check comes after 0.5 s, and then one comes every second. The age of a target is the time
since the later of two moments: the last update of its last known position, and the moment it became
lost. In practice the age counts from the moment it became lost. An engaged member is one, other
than the player, that has the target as its current target.

| Case | Dropped |
| --- | --- |
| Gone, dead, dying, disabled, deleted, or unconscious, or an essential actor that is [down](../physics/ragdoll.md#bleedout) | At this check |
| The group is searching and the target's stealth points have reached their maximum of 100 | At this check |
| Not lost | Never by time |
| Lost, no member engaged | Age over 30 s |
| Lost, a member engaged | Age over 60 s, and no counting member within 4,096 units of it |
| Lost, at least one member flees and none is left that does not flee | Age over 30 s, at any distance, engaged or not |

- A member counts for the 4,096 units when it lives, is in combat, and runs no package with the
  [Ignore Combat](groups.md#ignore-combat) flag.
- The choice of a new target refuses an essential actor that is down at once. Plain bleedout of an
  actor that is not essential does not remove it.
- The time is played time in seconds, not calendar time. It stops in menus that pause. That slowed
  time also slows it is not confirmed.

### Removals without the check

| Event | The player's own group | Groups of NPCs |
| --- | --- | --- |
| The combat of the target ends, for any reason | Drops it | Keep it |
| A script's `StopCombat` on the target | Drops it when its combat ends | Keep it |
| A script's `StopCombatAlarm` on the target | Drops it | Drop it |
| A Calm effect starts on a target that is in combat | Drops it | Drop it |
| A Frenzy effect starts on the target, which ends its combat | Drops it | Keep it |
| A Frenzy effect ends on the target, which ends its combat | Drops it | Drop it |
| The player [yields](groups.md#yielding), and the group accepts | Drops the members | Drop the player |

### After a drop

When a target is dropped, its record goes away. A member that had it as its target chooses again at
its next update. With no target to choose, its combat ends, after a running swing or bash has
finished.

When the group drops its last target, the AlertToNormal or LostToNormal line plays. The event
`OnCombatStateChanged` depends on what is left:

- With other targets left, no event is sent for this drop.
- For the last target, the event is sent for the member that says the line, with its present state:
  1 for combat, 2 for searching. The fight then ends, and the normal event with state 0 follows.

## DetectFriendDie

This line has its own path, and no group wait applies. The game sends the event for a killing by the
player only. A kill by an NPC, a summon, a follower, or a trap sends none. An NPC that sees another
NPC attack its friend acts at the first blow, not at the death ([below](#a-witness-to-an-attack)).

The event is not sent when one of these holds:

- the victim is not marked to raise the murder alarm;
- the player's crime reporting is switched off. This is most likely the switch that
  `SetPlayerReportCrime` sets;
- the victim is in a faction with the Special Combat flag, and the player is too, or the player is
  marked as a guard. A summon or a teammate counts as its leader here. Examples are
  `DGIntimidateFaction`, `CompanionsSingleCombatFaction`, `WESpecialCombatFaction`, and
  `MQSovngardeSparringFaction`.

Every High actor that is alive, conscious, enabled, and not paralysed is asked. The victim, a mount
with a rider, commanded actors, and the player's teammates are left out. There is no distance test,
only detection: a witness detects the victim or the killer when its detection value is above 0. The
death asks for a new check of both. A stored value counts by its age:

| Age of the stored value | Use |
| --- | --- |
| Under 1 s | Used |
| 1 to 2 s | Used, and a new check is asked for |
| Over 2 s | Counts as not detected, and a new check is asked for |

So a value from up to 2 s before the death can count. The event waits until both values exist. Then
it is handled once for that witness:

1. When the witness detects the killer and is in the victim's crime faction, the
   [crime report](../crime/reports.md) path runs, and nothing below happens.
2. Otherwise it must detect the victim, and one of these must hold:
   - it is a guard of that crime faction;
   - it is hostile to the killer;
   - it is a friend of the victim and not of the killer;
   - it is a friend of both and belongs to the crime faction.
3. It becomes angry with the player, starts combat with the killer, adds a
   [search point](search.md#search-points), and says DetectFriendDie about the victim.

The killer becomes a listed target even when the witness does not detect the killer. The search
point lies at the killer's exact place at that moment, with no random shift, and lives 40 s.

```mermaid
flowchart TD
    A[An NPC witnesses a killing<br/>by the player] --> B{Detects the killer and<br/>in the crime faction of the victim?}
    B -- yes --> G[Guard path: crime report]
    B -- no --> V{Detects the victim?}
    V -- no --> X[No line]
    V -- yes --> C{Guard of the crime faction, hostile to the killer,<br/>friend of the victim only, or friend of both<br/>and in the crime faction?}
    C -- no --> X
    C -- yes --> D[Start combat with the killer,<br/>search near the killer]
    D --> E[Say DetectFriendDie about the victim]
```

## A witness to an attack

A blow that lands sends a witness event for any attacker: a weapon, a projectile, a bash, or a
hostile spell. A missed swing and the start of combat send none. All of these must hold:

- the victim is not in combat and is not fleeing at that moment;
- the victim was not hostile to the attacker already;
- the attacker is not a guard;
- crime reporting for the player is on.

After the first blow the victim fights, so in practice the event is sent once, at the first blow.
The same attacker and victim are not reported twice while the record of the crime exists. Two other
things also send it: an assault alarm from a script or a package, and being caught while using
something that is owned.

A witness that detects both the attacker and the victim starts to fight the attacker, and gets a
search point for 40 s, when one of these holds:

- it is a guard of the victim's crime faction;
- it is hostile to the attacker;
- it is a friend of the victim and not of the attacker.
