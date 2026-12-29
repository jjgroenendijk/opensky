---
type: Game Behaviour
title: Combat groups
description: How a combat group starts, who joins it, when two groups merge or one splits, how the player, followers, and summons take part, and what a member with the Ignore Combat flag does.
tags: [engine, combat, combat-ai, npc, followers]
---

# Combat groups

Actors that fight on one side form a combat group. The group shares one [target list](loop.md), one
[search](search.md), and one [music state](strength.md#music-state-of-a-group). An actor is in one
group at most. It can be a target of many groups.

"High" below is the process level of the actors near the player.

## How a group starts

A group is made when an actor that is not fighting starts combat and gets no ally's group. That
actor is the only member, and its foe is the only target. The start is refused when:

- the starter is the player, is dead, is restrained, or is unconscious;
- the target is dead, or is the starter itself;
- the starter does not [accept the target](#who-accepts-a-target);
- the starter is a mount with a rider and may not fight then.

An actor that notices another one tries these reactions in order. The first that fits wins:

1. arrest the player, for guards only;
2. fight a hostile actor;
3. join an ally's fight;
4. warn;
5. watch the fight;
6. investigate;
7. flee;
8. look at a body.

A new fight with the player is refused when the player's own list already has 20 targets. An actor
that already fights is not refused.

## Who accepts a target

Before a target goes on a list, the game asks whether an actor would accept it. This is the
[hostility test](../ai/hostility.md) with the assumption that the target already fights the actor.
For most pairs it only refuses a friend or an ally.

The question has a direction: the actor is asked, and the target is not. When a group starts, the
starter is asked about its foe. When a target is added to a group that does not list it yet, every
member is asked. When an actor joins, it is asked about every listed target.

The first row that fits gives the answer:

| Case | Accepts |
| --- | --- |
| The actor is the target | No |
| Both belong to a faction with the Special Combat flag. A teammate counts as the player here, and a commanded actor as its leader | Yes |
| The target is not the player, and the actor is the player or one of the two is a teammate | Yes |
| The actor's Aggression is -1 | No |
| The actor has a leader: it is commanded, or it is a teammate and the target is the player | The table below |
| The actor is Frenzied | Yes |
| The target is the player, and the actor is angry with the player or is a guard with a reason to act against the player's crimes | Yes, a friend too |
| The actor's reaction to the target is friend or ally | Only when the target is Frenzied |
| The reaction is neutral or enemy | Yes, at any Aggression from 0 up |

A target with a leader is judged as its leader. So an NPC never accepts its own summon as a target.

An actor with a leader has its own rows:

| Case | Accepts |
| --- | --- |
| A teammate against the player | When it is angry with the player, or would attack for crimes and has an Aggression above 0 |
| A commanded actor against the player | When it is angry with the player |
| Every other case | Only when the target is in combat, is no child, and its group lists the leader or the actor |

Two guards have no rule of their own. When their factions have no relation, they are neutral, and
each accepts the other.

## Joining and merging

A bystander joins the group of a fighter that is its friend or ally by the
[help rules](loop.md#who-an-assisting-actor-fights). It must [accept](#who-accepts-a-target) every
listed target. It must not be a target itself, a friend of a target, or
[hostile](../ai/hostility.md) to a member. It gets the whole target list.

Two groups merge when a fighting actor is asked to join another group. Every member of each group
must accept every target of the other. One refusal stops the whole merge.

| What | After a merge |
| --- | --- |
| Members | All move to the receiving group |
| Target list | The missing targets are added |
| Record of a shared target | Keeps the higher detection value, the lower stealth points, and the later time and place. The counts of engaged members are added. The noticed and lost states come from the incoming group |
| Music state | A decided state of the incoming group replaces the receiver's state |
| Search, both groups searching | The live search points and the unsearched doors move over |
| Search, only one searching | The receiver keeps its state. An incoming search is lost |

```mermaid
stateDiagram-v2
    [*] --> Fighting: an actor starts combat and no ally's group takes it
    Fighting --> Fighting: a helper joins, or another group merges in
    Fighting --> Searching: every target is lost
    Searching --> Fighting: a target is no longer lost
    Fighting --> Split: a member of the player's group gets the player as a target
    Split --> Fighting: two new groups
    Fighting --> [*]: no member left
```

## Splitting and ending

One case splits a group: a member of the player's group gets the player as a target.

- That member leaves alone, into a new group with the player as its target.
- The player and the teammates that accept the new target go to another new group. It has a copy of
  the old list plus the traitor.
- Other helpers stay in the old group.

A member leaves when its own combat ends or when it dies. It leaves in the step that ends its
combat, and that end waits for a running swing or bash. The other members keep a target that this
actor could not choose. A group ends when it has no members.

## The player's group

The player is a member of its own group. The group appears when one of these happens:

- a group that is not searching lists the player, and the player detects, with a value above 0, a
  member whose current target is the player;
- the player is hit by an actor it detects;
- an actor that the player detects starts combat with the player.

An actor whose own combat ends, for any reason, leaves the list of the player's group in the same
step. Sight and detection do not matter for this. The groups of NPCs keep it as a target. An actor
that dropped the player but still fights somebody else stays on the player's list, and there the
[drop table](detection-dialogue.md#when-a-group-drops-a-target) decides.

The player leaves when its target list is empty. The player counts as in combat when any group that
lists it has members, or when its own list has targets. The player is not counted as an active,
fleeing, or engaged member. So a group with only the player never [searches](search.md), and it
drops a lost target after 30 s, never after 60 s.

The player's own detection checks feed the group's [record](../ai/detection.md#keeping-a-combat-target)
of a target as those of an NPC do. The player says no detection lines.

### Yielding

Putting the weapons away during a fight is a yield. It happens at the moment the sheathing starts,
and not at the end of the animation. Weapons, spells, and bare fists are the same. The player must be
in combat, and a group that searches counts. An order to sheathe a weapon that is already away does
nothing, so the player must draw and sheathe again for a second yield. A player that serves a jail
sentence, or has escaped from jail, cannot yield.

```mermaid
flowchart TD
    S[The player starts to sheathe in a fight] --> G{A guard on the player's list<br/>seeks the arrest?}
    G -- yes --> A[Surrender: the guards and the teammates stop,<br/>and a guard comes to arrest]
    G -- no --> W{Did a group accept a yield<br/>less than 600 s ago?}
    W -- yes --> N[Nothing happens]
    W -- no --> C[Set aside the player's crimes<br/>of the last 10 s]
    C --> E{For each group: is a member<br/>hostile with Aggression 0?}
    E -- yes --> F[The group fights on, with no line]
    E -- no --> P[The group makes peace,<br/>and the nearest member speaks]
```

The 600 s are seconds of play, and the wait starts only when a group accepted. Loading a save ends
it. A surrender neither tests nor starts it. The crime pages hold
[when a guard seeks the arrest](../crime/violent-crimes.md#when-guards-seek-the-arrest) and
[what a surrender does](../crime/violent-crimes.md#the-surrender).

Each group that lists the player decides on its own. It accepts when no member would be hostile to
the player with its Aggression counted as 0. So one angry member, or one guard with a crime reason,
refuses for its whole group. When the group accepts:

- the player leaves the group's list;
- the group's members leave the player's list;
- the member nearest to the player says a line of the subtype AcceptYield, code `ACYI`, in the combat
  category. A refusal has no line;
- a teammate on the group's list leaves the fight too, unless it is a commanded actor;
- an ally in the player's group that is no teammate can stay. When it and a member of the accepting
  group would be hostile to each other with Aggression 0, the ally fights on in a group of its own.

The combat of the members then ends in the normal way when they have no other target. No rule was
found that stops an aggressive actor from starting again at its next detection check.

The crimes that are set aside also lose their effect for the test. The victim's anger mark is
cleared, and so is the hostile state of its crime group when no other crime keeps it. So a group that
is hostile only because of a hit in the last 10 s can accept. Afterwards a crime against a member that
accepted is [deleted](../crime/violent-crimes.md#a-crime-deleted-by-a-yield), but its gold stays. A
crime against anybody else is put back, and its crime group is hostile again. Relationship ranks,
factions, and Aggression do not change.

On every yield that the wait does not block, loaded NPCs that flee from the player or watch the fight
stop doing so, also when all groups refuse.

## Followers

A follower and the player share one group. A teammate never starts a fight on sight. It waits until
it is hit, until the player is in combat, or until the player orders an attack. Such an order starts
the fight directly.

| Case | How they come together |
| --- | --- |
| The player attacks first | The hit makes the victim fight the player. When the player detects the victim, it goes on the player's list, and the player is in combat. At the follower's next detection check of the player, it joins the player's group and gets the whole list |
| The follower is attacked first | The hit puts it in its own new group, with that attacker as the only target. When the player also gets a target, the follower's next check of the player merges the two groups |
| The follower sees a foe first | It does nothing |

The follower joins only when all of these hold:

- it would help the player;
- it is not angry with the player over crimes;
- it accepts every target of the group;
- it is not hostile to a member of the group.

NPCs do not attack a teammate on sight when it is 4,000 units or more from the player.

## Summons

For the help test, a commanded actor counts as its caster. So it always helps its caster. It joins
the caster's group by the same join rule, when it notices the caster in combat. No rule was found
that puts it into the group at the moment of summoning. When it is hit before that, it makes its own
group, and the two groups merge later.

## Ignore Combat

An actor whose current package has the Ignore Combat flag still gets a group, a target list, and a
target. Its strength and its threat ratio are kept up to date.

- It does not move for combat, turn, draw, block, attack, flee, or choose items. It stays in its
  furniture.
- Its package and its scene go on.
- Combat puts no weapon in its hand. The package rules treat it as not fighting, so a drawn weapon
  can be put away.
- It says no alert, search, or combat lines.

| Reader | Answer |
| --- | --- |
| `GetCombatState` | 1, or 2 while its group searches |
| `IsInCombat`, `GetCombatTarget` | The normal combat answer |
| Battle music | When the group targets the player, the flag is not tested. Else a member with the flag is passed over in the [test for a member near the player](strength.md#when-battle-music-plays). Its strength still counts |
| "Cannot wait or fast travel while enemies are near" | It counts. The test looks for a living actor within 2,000 units indoors, or 3,000 outdoors, that lists the player or is hostile to the player. It does not test the flag |
| `OnCombatStateChanged` | Not known |

When a package with the flag starts during a fight, the combat behaviour stops at that package
change, and the group and the target stay. When it ends during a fight, the combat behaviour is
built again, and the actor fights. Foes treat the actor as a normal target, and helpers can still
join its group. It does not count as a member near a [lost
target](detection-dialogue.md#when-a-group-drops-a-target), and a watcher does not see it as a
fight.

## No group tactics

The game has no group tactic, no roles for members, no limit on how many attack at the same time,
and no morale value. None was found in the group's update, in the steps of the combat behaviour, or
in the game settings. One setting for a "group strategy" line distance is left over, and nothing
reads it. The chance to attack is per actor, and flanking comes from the actor's own
[style](../formats/combat-style.md).

These rules do look at the whole group:

- the shared target list, the [places around a target](movement.md#places-around-the-target), the
  group offensive multiplier, and the [threat ratio](strength.md#threat-ratio);
- the number of fleeing members against active members starts or stops a [search](search.md);
- members share search places: they keep 384 units apart, and one plans at a time;
- the limit of 20 targets on the player's list, above.
