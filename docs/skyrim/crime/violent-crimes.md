---
type: Game Behaviour
title: Violent crimes
description: Which deaths raise the murder alarm, what a witness to an attack does, when an assault counts as reported, when guards seek the arrest, and what a surrender does.
tags: [game, crime, guards, combat]
---

# Violent crimes

This page holds the rules for assault and murder. The general rules for witnesses and alarms are on
the [crime reports](reports.md) page.

## The murder alarm mark

A victim can be marked to raise the murder alarm. It is a state of the running game, not a flag in a
record. The game works it out anew at the start of each death, and reads it when the dying is
finished. The mark is set when all of these hold:

- The death has a killer. Any killer counts, but only a killing by the player goes on to the alarm.
- The victim is not in a fight, or the killer is on its list of targets.
- The victim did not start its present fight as the [aggressor](#the-aggressor).
- The victim would not be hostile to the killer by the
  [table of Aggression and reaction](reports.md#the-hostility-test). Aggression 3 never gets the
  mark.
- The victim has a crime faction: the one set on the reference, else the `CRIF` of its base. A
  commanded actor has none.
- When the killer is the player and the victim is the player's Friend or Ally, the victim does not
  have the "ignore friendly hits" state.

For the table, two things about the player matter:

- The enemy state of the victim's own crime faction is left out. The enemy state of its other
  factions counts.
- For a victim that is no guard, its anger with the player counts as Enemy. For a guard, neither
  anger nor enemy factions count, unless the player has the
  [attack on sight mark](reports.md#the-attack-on-sight-mark).

| Victim | Result |
| --- | --- |
| A citizen with Aggression 0, such as Belethor | Marked, also when it is angry and fights back |
| A guard | Marked, also when it fights the player over a crime |
| A citizen with Aggression 1 that is already angry with the player | Not marked |
| The same citizen, killed by the first blow | Marked |
| A bandit | Not marked. It normally has no crime faction, and it is hostile or the aggressor |
| An animal, such as a chicken, cow, horse, dog, deer, or wolf | Not marked. No such `NPC_` record that was checked has a crime faction |

On the local install, 1,066 `NPC_` records with a crime faction have Aggression 0, 372 have 1, one
has 2, and one has 3.

### The aggressor

An actor is the aggressor of a fight when both of these hold at its start:

- it was hostile by its own nature, and not over a crime;
- the other side was not hostile to it, and was not an aggressor itself.

An actor that joins an existing group takes this state from the first member of the group. The state
ends with the fight.

## A witness to an attack

[When an attack is seen](reports.md#when-an-attack-is-seen) lists which blows are sent to the
witnesses. An assault is also skipped when the victim is already in a kill move, or when both sides
are in Special Combat.

### Who is asked

Every High actor is asked, as for a killing. These are left out:

- the attacker, and the victim, which is handled apart;
- the dead, the disabled, the unconscious, and the paralysed;
- a ridden mount, commanded actors, and the player's teammates.

An actor must detect the attacker at the blow, with a value above 0. Otherwise it does not remember
the attack. Nobody is asked when the attacker is dead or disabled.

### What it does

A witness acts at its next AI update. It "cares" about a faction when that is its own crime faction,
or is in the shared crime list of its own. A witness to a theft, a trespass, or a murder takes the
same steps. The branch "Detects the victim" works only when the victim is an actor.

```mermaid
flowchart TD
    A[The witness acts] --> B{Detects the attacker and<br/>cares about the crime's faction?}
    B -- no --> V{Detects the victim, and<br/>has a reason to fight?}
    B -- yes --> C{In combat?}
    C -- yes --> I{Its faction ignores assaults?}
    I -- no --> F[Forgets the attack]
    I -- yes --> V
    C -- no --> J{Its faction ignores assaults?}
    J -- yes --> N[Says AssaultNC,<br/>leaves the witness list]
    J -- no --> H{No guard, and<br/>hostile to the attacker?}
    H -- yes --> K[Starts combat, with no line]
    H -- no --> P[Says Assault,<br/>gets the Alarm package]
    V -- yes --> S[Starts combat with no line,<br/>adds a 40 s search point]
    V -- no --> L[Leaves the witness list]
```

A reason to fight is one of these:

- it is a guard that cares about the faction;
- it is hostile to the attacker;
- it is a friend of the victim and not of the attacker;
- it is a friend of both and cares about the faction.

When its detection values for the two do not exist yet, the witness stays on the list and tries
again at a later update.

- **Guards.** A guard with the Alarm package pursues. So a guard of the crime faction starts a fight
  through this path only when it no longer detects the attacker.
- **Anger.** A witness becomes angry with the player only when it starts combat here and the
  attacker is the player. One that only raises the alarm does not.
- **Lines.** At most 2 witness lines are said for one crime. The victim also says an Assault line at
  the blow itself, whether it detects the attacker or not. A speaker must be alive and have a crime
  faction, so an animal says nothing.

### When it counts as reported

An assault is reported in one of two cases:

- a witness detects the attacker, detects the player, cares about the faction, and is not hostile to
  the victim;
- the victim lives and detects the attacker.

An [assault alarm from a script](script-alarms.md) follows the same rule without a blow. A witness
that starts to fight only because it detects the victim can still [charge the gold
later](#the-later-charge-of-a-witness).

When the attacker is the player and the assault is reported:

- the gold is charged;
- the victim becomes angry, also when it is a guard;
- the crime faction becomes an enemy of the player;
- every loaded guard of that faction that detects the player starts to fight at once.

### The later charge of a witness

Any witness, not only a guard, can turn on the player because of a blow that added no gold, as one
against a [raised actor](../magic/raising-a-corpse.md#the-second-death):

1. At one update the witness turns on the player. It becomes angry, starts combat, and gets a search
   point of 40 s at the player's place.
2. At its next update it is tested, one time. It charges when it is in combat, it is searching, and
   the crime has no gold yet.
3. It forgets the crime, charged or not.

"Searching" is the state in which `GetCombatState` returns 2: the whole combat group has lost every
target ([search](../combat/search.md)). The search point does not start it. A witness that starts a
new fight in a group of its own is not searching yet, so it never charges. In practice only a
witness whose group was already searching when it turned adds the gold.

The gold is the assault value of the witness's own crime faction. A witness without a crime faction
charges nothing. The charge is made once for each crime, because the next witness finds its gold.
When the assault value is 0 the crime still has no gold, so the next witness can charge too. It then
uses the faction that the first witness put on the crime.

| Effect | The later charge | A reported assault |
| --- | --- | --- |
| Violent crime gold | Yes | Yes |
| The notice of added gold | Yes, for an amount above 0 | Yes |
| The faction is an enemy of the player for 24 game hours | Yes, also for an amount of 0 | Yes |
| The "being arrested" mark is cleared | Yes | Yes |
| The faction seeks the arrest | No | Yes |
| Every guard of the faction that detects the player fights at once | No | Yes |
| The alarm spreads to others | No | Yes |
| The victim becomes angry | No | Yes |

So no guard is sent. Guards react later, by the normal rules for a player with crime gold.

## When guards seek the arrest

"Seeks the arrest" is a state of a crime faction, not of one guard. It holds the moment when it
began. These start it:

- a reported assault or murder by the player;
- a refused arrest;
- drawing the weapons again after a surrender;
- an escape from jail, when a guard is fighting the player.

The faction seeks the arrest while it is an enemy of the player, for at most 24 game hours, and the
state began less than 300 seconds of play ago. After that it still does while a guard is on the
player's list of targets. The first test without such a guard ends it.

These clear it:

- the last crime against the faction is deleted;
- the player surrenders to a guard of the faction;
- the player gets the ["being arrested" mark](#the-being-arrested-mark).

A guard whose faction is in this state attacks at once and does not arrest. The same guard accepts a
surrender.

## The surrender

The player surrenders by [yielding](../combat/groups.md#yielding) while a guard on the player's list
seeks the arrest:

1. The player's teammates stop fighting.
2. The player is marked as surrendered. The count of guards that pursue goes to 0, and the guard's
   faction no longer seeks the arrest.
3. Every guard on the player's list stops its combat. It gets the player's latest reported assault
   or murder as its alarm, unless its faction ignores that crime.

Then the normal [approach of the guards](reports.md#guards) follows, with the limit of 4 guards and
the move of the gold to the guard's faction. Other enemies, such as bandits in the same fight, do
not stop.

When the player draws the weapons again while surrendered, the faction seeks the arrest again, and
the guards that detect the player attack.

## A crime deleted by a yield

A [yield](../combat/groups.md#yielding) that a group accepts deletes the crimes of the last 10 s
against its members.

- The gold stays charged, violent and non-violent.
- The crime no longer waits for its witnesses. Killing them no longer takes the gold off, and no
  `ADCR` event is sent for it.
- "Assaults" does not go down.
- The crime leaves the memories and the Alarm packages of its witnesses. A package that held only
  this crime ends.
- The victim's anger is cleared. When no other crime has that faction, the faction is no enemy any
  more and no longer seeks the arrest.

## The "being arrested" mark

The mark on the player ends the pursuit of every guard. `StopCombatAlarm` on the player
[sets it](../scripting/papyrus-actor-natives.md#stopcombat-and-stopcombatalarm). While it is on,
each loaded actor does this at its AI update:

- it ends the enemy state of the faction of every crime it knows;
- it loses its own anger;
- it ends the "seeks the arrest" state of its own crime faction;
- it forgets the crimes it knows.

A faction whose crimes no loaded actor knows stays an enemy until its 24 game hours are over. The
mark stays until the next crime by the player that is reported or charged, or until an arrest event.
