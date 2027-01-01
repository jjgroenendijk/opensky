---
type: Game Behaviour
title: Aggro radius
description: "How an actor that is not hostile warns a stranger near it and then attacks: the Aggro Radius Behavior distances, the reaction test, and the warning timer."
tags: [engine, ai, combat, detection]
---

# Aggro radius

An actor that is not hostile can still warn a stranger near it and then attack. This page belongs
to [combat behaviour](../combat/behavior.md), and the check that starts it to
[detection](detection.md).

The AI Data tab has an Aggro Radius Behavior box with three distances: Warn, Warn/Attack, and
Attack. A vanilla skeever is unaggressive and uses
this rule, with 2,048 and 1,024 units for the two outer distances. So it attacks a player who
stays near it, although its faction reaction to the player is neutral.

The game runs the rule on each [detection](detection.md) result of 0 or more, so the
actor must at least have noticed the target. The rule starts a warning when all of these hold:

- the box is ticked;
- the actor's current package has [interrupt flag](../formats/packages.md#interrupt-override-and-interrupt-flags)
  `0x40`, or the actor has no package;
- the actor is not taking an order from the player;
- the target is nearer than the largest of the three distances, measured in 3D;
- the target is alive and is not already a target of the actor's combat group;
- the actor would attack the target by the reaction test below;
- the actor is not already warning.

The reaction test is not the actor's normal hostility rule:

| Actor's Aggression | Actor's reaction to the target | Qualifies |
| --- | --- | --- |
| Frenzied | Any | Yes |
| Other | Enemy or Neutral | Yes |
| Other | Ally or Friend | Only when the target's own Aggression is Frenzied |

The perk entry point Get Should Attack can change the result. An actor that is a teammate of the
player qualifies only for a target in combat with the player or with the actor itself. When the
target is a teammate of the player, or an actor the player commands, the test is run against the
player in its place. Apart from that, the rule is the same for an NPC target as for the player,
so a warning actor also warns a stranger NPC that comes near.

An actor already in combat uses the Attack distance alone and starts combat at once. The
target can be the player or an NPC. The box, the package flag, and the order count here too.

The package flag and the order are tested only at the start. A warning that runs goes on without
them. They do not stop normal hostility either: an enemy still attacks.

Every start of combat, from this rule, a hit, an alarm, a script, or a rider's attack order,
passes one gate for a ridden mount. A ridden mount with the `ActorTypeHorse` keyword never
starts combat. Any other ridden mount starts it only when its race has flags 2 `0x10`
([race data](../formats/race-data.md)), and one with no race never does. When the rider is the
player, the gate also refuses during a flight to a fast-travel marker and while the player
gets off. The gate looks only at the mount and its rider, not at the target.

```mermaid
flowchart TD
    A[Noticed target inside a distance] --> B{Inside Attack?}
    B -- yes --> H[Attacks]
    B -- no --> W[Stands, faces the target,<br/>draws, tracks it with the head]
    W --> T{5 s passed?}
    T -- no --> W
    T -- yes --> C{More than 2 warnings given?}
    C -- yes --> H
    C -- no --> L[Says a warning line;<br/>counts it inside Warn/Attack]
    L --> W
    W -- target leaves all distances --> R[Count and timer cleared,<br/>weapon sheathed]
```

While it warns:

- The game gives the actor a warning package that holds the target and the three distances.
  At its start the actor turns to the target's position.
- The actor stands idle, draws its weapon, and holds the target as its head-tracking target at a
  high priority: [look slot](../animation/head-tracking.md#what-an-actor-looks-at) 5.
- The right-hand weapon decides the turn. With a bow, a crossbow, or a staff, the actor turns its
  body toward an aim point that leads the target by the ammunition's projectile speed and
  gravity, within 1 degree. It does not pull the string and plays no aim idle. With a melee
  weapon, bare hands, or a spell, it turns to the target's position. The first turn ends within 5
  degrees. After it, a new turn starts when no other turn runs and the target is further off than
  the race's [angular tolerance](../formats/race-data.md). It ends inside that tolerance. Example:
  a Nord with a sword (5 degrees) stays at 4 degrees off and turns at 6. With a bow it turns at 3.
  A mage does not ready its spell.
- A timer runs while the target is inside any distance. Every `fWarningTimer` seconds (5) the actor
  says a warning line. The line needs the actor to face the target within 20 degrees (80 while
  moving) and to detect it at that moment. The timer then starts again. If the actor does not face
  or detect the target, there is no line and no count, and the timer does not start again: the actor
  tries again at each update.
- The warning counts only inside the Warn/Attack distance. Outside it, inside the Warn distance, the
  line is said and the timer starts again, but nothing is counted. `GetTrespassWarningLevel` returns
  the count, and `GetActorAggroRadiusViolated` returns 1 while the actor warns.
- At a timer end with more than 2 warnings counted, the actor attacks, unless the target is in the
  Warn distance alone. So it warns three times and attacks after about 20 s. Inside the Warn
  distance alone it warns for ever.
- Inside the Attack distance it attacks at once.
- An actor with Aggression 0 and Confidence 0, both together, flees where another would attack.
  This applies at two moments: when a warning turns into an attack, and when a shot of the player
  lands near the actor inside its warn radius. At an ordinary start of combat it also needs race
  flag `0x2` ([race data](../formats/race-data.md)) and a target.
  Confidence 0 alone also makes an actor flee, but later, by the
  [strength ratio](../combat/behavior.md#confidence-and-assistance) of the fight.
- An actor with Aggression 0 that is not in combat can also flee from a hostile actor on a detection
  result of 0 or more. It does so when its own strength divided by that actor's strength is below its
  Confidence threshold. So this works at any Confidence but Foolhardy. It runs, prefers a load door,
  says a Flee line while it stands, and stops after 5 s without a foe ([outside a
  fight](../combat/fleeing.md#outside-a-fight)).
- When a warning turns into an attack on the player, the actor is also marked as angry with the
  player.
- A warning actor can change to a nearer actor that it detects now, or detected in the last 5 s,
  inside the largest distance. That distance is flat, and a guard measures it from the centre of the
  place it guards. For a guard, the new actor must also pass the owner and SuspiciousOf tests of the
  [Guard procedure](package-schedules.md#guard).
- When the target leaves all three distances, the count and the timer are cleared, the actor
  sheathes, and it keeps its head on the target for 5 s. The target then drops to the lowest
  head-tracking priority, look slot 0, so any other look target wins. The head follows the
  target's live position, not the place where it left. The warning ends when the target is
  gone or dead, or when the actor has not detected it for more than 5 s.
- An actor that is attacked while it warns attacks (the wiki).

The line has the Trespass subtype (`TRES`) and is aimed at the target. The Guard procedure warns by
these rules too, with its own three distances ([guard](package-schedules.md#guard)).
