---
type: Game Behaviour
title: Hostility
description: How relationship ranks map to reactions, how rank and faction relations combine, how the AIDT
  Aggression value turns a reaction into a drawn weapon, and friendly fire.
tags: [engine, combat, hostility, factions, relationships, npc]
---

# Hostility

The derivation answers what one actor makes of another. Two facts come out, and they are different:

- the reaction: what the records say about the pair;
- the hostility: whether that reaction, with this actor's own aggression, means a drawn weapon.

The records are on the
[factions](../formats/factions.md) and [relationships](../formats/relationships.md) pages.

The Creation Kit wiki says "relationships override factions"
(<https://ck.uesp.net/wiki/Relationship>).

## The four reactions

The Creation Kit uses four reactions, from friendliest to most hostile: `ally`, `friend`,
`neutral`, and `enemy`. A `FACT` `XNAM` holds one directly. A `RELA` rank maps onto them in the
groups the wiki gives:

| Reaction | Relationship ranks |
| --- | --- |
| `ally` | Lover, Ally |
| `friend` | Confidant, Friend; the game starts a Confidant at `ally` (below) |
| `neutral` | Acquaintance, Rival, Foe |
| `enemy` | Enemy, Archnemesis |

Rival and Foe are Neutral, not Enemy. Two actors who dislike each other do not attack on sight
unless one of them is Very Aggressive, which is how strangers are treated too.

## How the game combines rank and factions

In the game the relationship rank and the faction relations are not separate rows. The rank gives a
start value, and every faction pair then merges into it. The friendliest reaction that is not
Neutral wins:

```mermaid
flowchart TD
    A[Rank of the observer toward the target<br/>none: Acquaintance] --> B{Confidant or higher?}
    B -- yes --> ALLY[Ally, factions not read]
    B -- no --> C["Start value: Friend for Friend,<br/>Enemy for Enemy or Archnemesis,<br/>else Neutral"]
    C --> D[Each pair: a faction of the observer,<br/>a faction of the target]
    D --> E["The observer's faction XNAM entry<br/>for the target's faction<br/>missing: Neutral"]
    E --> F{Merge}
    F --> G[Neutral is replaced by anything]
    F --> H[Enemy is replaced by Friend or Ally]
    F --> I[Friend is replaced only by Ally]
    F --> J[Ally ends the loop]
```

- A membership with rank -1 takes no part. One with a rank of -2 or lower still counts.
- Toward the player, the rank counts only when the observer's base is Unique. For any other NPC it is
  0.
- Only one direction is read: the observer's factions' relations toward the target's factions. The
  target's relations back are not read.
- So one Friend pair beats any number of Enemy pairs, and a faction Friend also beats an Enemy that
  came from the rank.
- The same combined reaction feeds the aggression test below and Assistance: "helps allies" helps an
  Ally only, "helps friends and allies" an Ally or a Friend.
- Toward the player, a crime faction or a faction that marks the player as an enemy makes the
  observer regard the player as an Enemy before the rank and factions are read.

Vanilla depends on this rule. At Helgen, the Imperial soldiers and the Stormcloak prisoners are in
`CWImperialFaction` and `CWSonsFaction`, which are enemies, and both sides are also in
`MQ101TemporaryFriendsFaction`, whose only relation is Friend to itself. The shared Friend pair
makes them Friends, so nobody fights during the execution. `MQ103TemporaryFriendsFaction` and
`MQ306TemporaryFriendsFaction` work the same way.

Worked example: an Imperial Soldier regards a Stormcloak prisoner. No `RELA` record names them, so
the start value is Neutral. `CWImperialFaction` toward `CWSonsFaction` gives Enemy, which replaces
Neutral. `MQ101TemporaryFriendsFaction` toward itself gives Friend, which replaces Enemy. The result
is Friend, and an Aggressive soldier attacks only an Enemy.

A script-set rank wins over the written one inside row 3. That is what `Actor.SetRelationshipRank`
means ([relationship ranks](../scripting/papyrus-faction-natives.md#relationship-ranks)). The player
takes part with the `Player` base record.

## Aggression draws the weapon

The reaction alone decides nothing. The Creation Kit puts that on the actor, in the `AIDT`
Aggression value, "in conjunction with Faction Relationships"
(<https://ck.uesp.net/wiki/AI_Data_Tab>):

| Aggression | Attacks on sight |
| --- | --- |
| Unaggressive | Nobody |
| Aggressive | Enemies |
| Very Aggressive | Enemies and neutrals |
| Frenzied | Everybody |

The table holds only for an actor without a leader. [Teammates and commanded
actors](#teammates-and-commanded-actors) have a rule of their own, which comes first. In the game,
hostility by aggression has more cases than this table:

- An Unaggressive actor is hostile only to an Enemy that carries a special "attack on sight"
  mark.
- An Aggressive actor is hostile to an Enemy only. A Very Aggressive one is hostile to an Enemy
  or a Neutral. A Frenzied one is always hostile.
- A target that has a leader is judged as its leader.
- A target that fights the observer is hostile, unless the observer counts it as an Ally or a
  Friend. That exception does not hold when the target is Frenzied. The rule does not hold while
  the target flees. It does not apply to the player, who uses the "angry with the player" mark.

Hostility alone does not always start a fight on sight:

- A teammate of the player does not attack a foe on sight. It waits, as in
  [followers](../combat/groups.md#followers).
- Nobody attacks a teammate on sight that is 4,000 units or more from the player.

### Teammates and commanded actors

The leader of a teammate is the player. The leader of a commanded actor is the one who commands it.
The test for hostile asks these questions in this order, and the first that fits gives the answer:

1. The observer has Aggression -1, or it is its own target: not hostile.
2. The observer is a teammate or is commanded. Then its own Aggression does not count, so a Frenzied
   teammate is not hostile to everybody. This also holds when both are teammates.
   - Toward the player, it is hostile when it carries the "angry with the player" mark. A teammate is
     also hostile when it would attack the player for a crime and its Aggression is above 0.
   - In every other case, the player included, it is hostile only when the target is in combat, is not
     a child, and has the leader or the observer on its
     [target list](../combat/loop.md#who-is-on-the-target-list). Any place on the list counts, and not
     only the actor that the target fights at the moment.
3. The target is a teammate or is commanded: the answer is the observer's answer for the target's
   leader. For a teammate that is the player.
4. The observer has Aggression 3: hostile, and the reaction is not read.
5. The reaction and the Aggression decide, as in the table above.

So a summoned atronach of an NPC does not take over the answer of its commander. The mage is hostile
to the player, but the atronach is not, until the player has the mage or the atronach as a target. It
is not enough that the mage has the player as a target. The usual rules hold again when the command
ends, and also while the commander cannot be found.

Frenzy raises the Aggression to 3, so it makes no teammate or commanded actor hostile to everybody.
It does stop the fight that the actor is in, as it starts and as it ends.

There is no stored mark "hostile to this one actor" between two NPCs. Example: an NPC hits a neutral
NPC, and they fight. After the fight they are not hostile the next time they meet. Only a change of
Aggression, faction, or rank changes that. The player is different: the "angry with the player" mark
and the crime marks are stored.

### When the target is an NPC

One test serves the player and an NPC as target. These parts differ:

| Rule | Target is the player | Target is an NPC |
| --- | --- | --- |
| Relationship rank | Counts only for a unique observer | Always counts |
| The target fights the observer | The "angry with the player" mark takes its place | Hostile, as in the list above |
| A faction's "player is an enemy" mark, seen crimes, and the disguise | Count | Do not exist |
| Attackers on the target's list | At most 20 | No limit |
| A guard turns back to an arrest | Yes | Never |
| Friendly-fire counts | Yes | No. An NPC's blow on a friend or an ally starts no fight |

An aggression value the spec does not name attacks nobody. An actor with no readable `AIDT` is
unaggressive. Guessing upward, into a drawn weapon, is the harmful direction.

No `FACT` relation and no `RELA` record names the pair, so the reaction is the default, Neutral. The
bandit is Very Aggressive, and Very Aggressive attacks neutrals. A Whiterun guard next to it gets
the same Neutral reaction and stays calm, because a guard is only Aggressive.

The game caches the reaction per pair. Each High-level actor keeps one record per other actor. A new
record holds "unknown"; the first question for the pair works out the reaction and stores it, and
later questions reuse it. The cache is used only when the other actor is at the High
[process level](ai-process-levels.md) and the asking actor has running AI data; otherwise the
reaction is worked out on every call and nothing is stored.

- The values are unknown, neutral, enemy, ally, and friend.
- A record has one direction. A's record about B is not B's record about A.
- No timer ends a stored reaction. It stays until something clears it.
- When the observer leaves the High level, all its records are deleted.
- When the other actor leaves the High level, the observer keeps its record but does not use it.
  When that actor returns, the old value counts again, unless a reset cleared it.
- A record goes when the other actor no longer exists.
- A second, short cache keeps the yes or no answer to "is hostile", only for the same instant of
  game time, which is one frame.

Two resets clear the stored reactions:

- A full reset for one actor works only when that actor is at the High level. It clears its
  records, every High-level actor's record about it, and the player's record about it. The actor and
  each one that had such a record run detection again at their next detection update. An actor with
  no record about it does not look earlier.
- A smaller reset clears only some records, as in the table below.

A full reset of an actor happens when:

- its faction membership or rank changes, by script or by console, for example through
  `RemoveFromAllFactions`. This holds for any actor;
- the actor is the player, and the "player is an enemy" mark of a crime faction is set, cleared,
  or runs out;
- the actor is the player, and an actor's own "angry with the player" mark changes. That happens
  when combat with the player or an alarm about the player starts or stops, and when the marked
  actor dies or is resurrected;
- the actor is the player, and a Disguise effect starts or ends.

A Disguise makes others judge the player as if the player were the effect's target. The caster is
not checked. At its start the target is stored as the player's disguise, the player gets one full
reset, and a target that is hostile to the player stops combat. While it is stored:

- An observer that judges the player reads the factions and the relationship of the stored actor.
  The tests that belong to the player alone are skipped: the "player is an enemy" mark of a faction,
  and the "angry with the player" mark.
- The stored actor itself has the reaction Ally to the player.
- An effect on the player stores the player, so nothing changes.
- When the stored actor no longer exists, the normal rules apply.

There is one disguise at a time, and a new one replaces it. At the end of an effect the disguise is
cleared and the player gets a full reset, but only when the stored actor is still the one of this
effect. No effect in the masters has this type.

| Cause | What is cleared |
| --- | --- |
| Papyrus `SetAlly` or `SetEnemy` between two factions | All records held by all High-level actors and by the player |
| Papyrus `SetPlayerEnemy` on a faction | A full reset of the player |
| Papyrus `SetRelationshipRank` | Only the record of the first actor about the second. That actor's next detection pass runs at once |
| Papyrus `SetReaction` or `ModReaction` on a faction | Nothing. [They never change hostility](../scripting/papyrus-faction-natives.md#faction-reactions), so no reset is needed. The Creation Kit wiki disagrees, and the running game has not confirmed either |

## Friendly fire

A blow from the player on a friend or an ally does not always make it hostile. The actor counts
the player's blows and attacks only when the count passes what it allows
([Friendly Fire](https://ck.uesp.net/wiki/Friendly_Fire)):

| Reaction to the player | In combat | Out of combat |
| --- | --- | --- |
| Friend | `iFriendHitCombatAllowed`, 4 | `iFriendHitNonCombatAllowed`, 0 |
| Ally | `iAllyHitCombatAllowed`, 1000 | `iAllyHitNonCombatAllowed`, 3 |
| Neutral or enemy | attacks at once | attacks at once |

- A count of 1000 or more has no limit. The ally's count then stays at 1.
- A blow less than `fFriendMinimumLastHitTime` (0.5 seconds) after the last one does not count.
- Each blow is forgotten `fFriendHitTimer` (10 seconds) after it landed. The other blows still count.
- "In combat" means the struck actor is fighting at that moment.

For example, the player's arrow hits a friendly guard who fights a dragon. The guard counts one
blow and keeps fighting the dragon. The fifth blow, each more than half a second apart and within
10 seconds, turns the guard on the player.

A teammate has no exception here, so it uses the limits of its own reaction. An actor that somebody
commands has these rules:

- **The player commands it.** A Friend has the limits of a friend. Any other one, also a Neutral or
  an Enemy, has the limits of an ally. So the fourth counted blow within 10 seconds, out of combat,
  turns a summoned atronach on the player. It must be alive and detect the player. It then gets the
  "angry with the player" mark and fights the player, although it is still commanded.
- **An NPC commands it.** It has the limits of its own reaction. A reanimated actor gets no mark
  from a blow.
