---
type: Game Behaviour
title: Behavior state machines
description: How a behavior graph state machine enters a state, which transition wins, the transition flag map checked against the install, the condition grammar, and crossfades.
tags: [engine, animation, havok, hkx, behavior]
---

# Behavior state machines

A `hkbStateMachine` moves a character between states, such as standing, walking, and jumping. The
rest of the runtime is on the [behavior graph runtime](behavior-runtime.md) page.

## States

A machine holds one current state and a transition in progress, which can hold the
transitions it interrupted.

Entering picks the start state. The first match wins:

1. The state ID a parent's transition named with `FLAG_TO_NESTED_STATE_ID_IS_VALID`. This is how a
   parent machine sends the machine inside its destination state to a chosen state, instead of that
   machine's own start state. A start state set by the path of a [global
   wildcard](#global-wildcards) has the same place.
2. For `m_startStateMode` 2, a random enabled state, drawn by `m_probability`. 121 of the 1,963
   machines in the vanilla player graph use that mode.
3. For `m_startStateMode` 1, the value of the variable at `m_syncVariableIndex`.
4. `m_startStateId`, with any binding on `startStateId` applied. The vanilla data uses that binding
   a lot. Mode 3, the chooser, also uses it.

A start state the machine does not hold, or one that is disabled, falls back to the first enabled
state in array order.

Entering raises the state's `m_enterNotifyEvents` and the machine's
`m_eventToSendWhenStateOrTransitionChanges`. Leaving raises `m_exitNotifyEvents`. So does
deactivation: a machine that is no longer reached leaves its state.

## What a machine publishes

A machine writes three values back into graph variables. The game reads some of them, such as
`bIsSynced` and `iSyncIdleLocomotion` ([actor state](actor-state-graph.md)).

| Member | Written |
| --- | --- |
| `isActive` (output binding) | True when the machine activates and after each update. False at the moment it deactivates, which can be in an event pass |
| `currentStateId` (output binding) | The current state ID, on each update that reaches the machine |
| `m_syncVariableIndex` | The current state ID, when the index names a variable |

The sync variable is the same one that `m_startStateMode` 1 reads on entry. So two machines that
share it enter the state that the other one last published.

The old machine deactivates after the new one activates. When both have the same `isActive` variable,
it reads false for that moment. The new machine writes true again after its next update.

## Transitions

Candidates come from two places: the current state's `hkbStateMachineTransitionInfoArray`, then the
machine's `m_wildcardTransitions`, which apply from any state. A candidate fires when all of these
hold:

- `FLAG_DISABLED` is clear.
- Its event arrives. An event raised during an update moves the machine at the end of that same
  update ([the order of events](behavior-runtime.md#the-order-of-events)).
- Its `m_toStateId` names an enabled state. The state must differ from the current one, unless the
  transition has `FLAG_ALLOW_SELF_TRANSITION_BY_TRANSITION_INFO`.
- If `FLAG_USE_TRIGGER_INTERVAL` or `FLAG_USE_INITIATE_INTERVAL` is set, that interval is open. An
  interval opens when its `m_enterEventId` is raised and closes on its `m_exitEventId`. Every time
  bound in the vanilla player graph is zero, so a non-zero bound is counted.
- Its condition holds (see below).
- With `FLAG_FROM_NESTED_STATE_ID_IS_VALID`, the machine inside the current state is in
  `m_fromNestedStateId`. A modifier generator round that machine makes no difference. In
  `dragonbehavior.hkx`, `ST_Land` holds its machine inside the modifier generator `MG_Land`, and all
  eight `PerchLandEnd` transitions to the perch states name a nested state of it. They are the only
  way from a perch landing to its perch.

Of the candidates that can fire, the highest `m_priority` wins.

### Global wildcards

A wildcard with `FLAG_IS_GLOBAL_WILDCARD` (`0x400`) also fires while its own machine is not
active. A wildcard with only `FLAG_IS_LOCAL_WILDCARD` (`0x800`) fires only while its machine is
active.

The game keeps one list of the global wildcards of a whole character. It makes the list when the
graph is linked:

1. It walks every node, active or not, depth first from the root, through every referenced
   behaviour file at any depth. The children go in file order: the states of a machine in array
   order, disabled ones too, the children of a selector or blender in array order, and the default
   child of a bone switch first.
2. It visits each node once. A character has one instance of each behaviour file, however many
   nodes refer to it. So a machine is in the list with the first path that leads to it, and a
   later reference adds nothing.
3. One machine keeps one global wildcard for each event: the one with the highest priority, and
   the first on a tie. When its condition fails, the machine's others are not tried.

An event is matched by name for the whole character, because each file numbers its events on its
own. A file on the path does not have to declare the event. For each event:

1. The event goes to the active nodes first. A file that does not know the event is skipped.
2. The game searches the list only when none of them took a transition on the event. It searches
   once for the whole graph, not once for each machine.
3. A wildcard fires when its own machine is inactive and its condition, if it has one, holds. The
   disabled flag and the intervals are not tested. Every wildcard that matches fires, in list
   order. Priorities are not compared between machines.
4. The target becomes the next start state of the wildcard's machine. Going up the path, each
   inactive machine gets the state that leads down the path as its next start state. This start
   state wins over the start mode and over a binding on the start state.
5. The first active machine above makes a transition into its state on the path. It is the only
   one that does: the machines above it do not change.

That transition has rules of its own:

- The machine also makes it when it is in that state already. It leaves the state and enters it
  again, with the exit and the enter events. An effect whose self-transition mode is "reset" starts
  the contents of the state from the beginning. With another effect they keep running.
- It uses the effect and the flags of the wildcard. When the active machine has a usable
  transition of its own to the same state with a higher priority, it uses that one's.
- It starts even when the running blend refuses other transitions.

Selectors, blenders, and variables do not change. So a selector on the path can keep the wildcard's
machine hidden. The event then still counts as taken, and the active machine above still enters
its state again, but the target is not entered and sends no events. The start state stays stored
and is used once, the next time that machine becomes active.

For example, the arm machines in `mt_behavior.hkx` have global wildcards on
`OffsetBoundStandingCartStart`. A prisoner's cart exit clip sends that event near its end, and
the top machine of `0_master.hkx` then leaves `Cart_State` for the state that holds the
locomotion file ([how an exit state ends](../world/vehicles.md#how-an-exit-state-ends)).

`IdleCartExitInstant` goes one file deeper. `0_master.hkx` does not declare it. `0_master.hkx`
refers to `mt_behavior.hkx` in 14 places, and the path goes through the first, `MT_H2H_State`. That
file refers to `idlebehavior.hkx`, which holds the wildcard to `SpecialCartExitIdle` ([the quick
exit](../world/vehicles.md#the-quick-exit)).

Evidence from the install: in `0_master.hkx`, no `Master_Behavior` transition targets `Cart_State`.
The `Cart` machine inside it has seven wildcards with flags `0xd00`, among them
`IdleCartPrisonerCIdle`, `IdleCartDriverIdleStill`, and the five sway events. The other cart events
carry `0x900`, without the global bit.

The state changes when the transition starts: `currentStateId` becomes the destination, and the
effect only fades out the old pose. The exit events of the old state, those of the machines active
inside it, and the enter events of the new state go into the event queue at that moment. Their
own effect never drops them. `FLAG_DELAY_STATE_CHANGE`
postpones that: the source state stays current until the effect ends. It is set on 14 of the
3,769 transitions in the vanilla player graph. A transition with no effect ends every blend and
switches at once.

An event that arrives during a crossfade can start a new transition. The new effect fades from the
running blend, which keeps running and advancing, to its own target. At most
`m_maxSimultaneousTransitions` run at once; the oldest ends first. A running transition refuses the
new one when:

- it has `FLAG_UNINTERRUPTIBLE_WHILE_PLAYING`, or
- the new one has a lower `m_priority`, or
- it is a delayed state change with `FLAG_UNINTERRUPTIBLE_WHILE_DELAYED`.

Entering a state starts its generator from the beginning, even when the old state is still
blending out of it. Nodes that the old state also runs keep their state. The swinging blade trap
(`meshes\traps\swingingblade\trapbladeswinging01.hkx`) shows why. Its script waits for `Reset`
at the end of the swing and raises `Single` again in the next update. That update still blends
out of the finished swing. Without the restart, the swing clip stays at its end. In the game,
the blade swings again and again.

The four machine-level event IDs are checked only when no transition fired:

- `m_returnToPreviousStateEventId` goes back one state, when there is one and it differs from the
  current one. A transition with `FLAG_DISALLOW_RETURN_TO_PREVIOUS_STATE` cannot be returned
  through.
- `m_transitionToNextHigherStateEventId` and `m_transitionToNextLowerStateEventId` step through the
  sorted state IDs, and respect `m_wrapAroundStateId`.

- `m_randomTransitionEventId` picks one of the transitions that could fire from the current state
  and the wildcards, leaving out those with `FLAG_DISALLOW_RANDOM_TRANSITION`. The pick is by the
  target state's `m_probability`. Mode 2 start states draw from the same kind of random number.
  The game seeds one generator per character.

Of 530 machines in the two `mt_behavior` files, four name a random transition event and none name
the other three.

## The flag map

The `hkbStateMachineTransitionInfo::TransitionFlags` names come from the same open-source lineage
as the byte layouts ([Havok behavior scope](havok-behavior-scope.md)). Every bit the
runtime uses was then checked against the install:

| Bit | Name | Use in the vanilla player graph |
| --- | --- | --- |
| `0x1` | `USE_TRIGGER_INTERVAL` | 24 transitions |
| `0x2` | `USE_INITIATE_INTERVAL` | 144, each with an event pair |
| `0x4` | `UNINTERRUPTIBLE_WHILE_PLAYING` | 70 |
| `0x8` | `UNINTERRUPTIBLE_WHILE_DELAYED` | Never set |
| `0x10` | `DELAY_STATE_CHANGE` | 14 |
| `0x20` | `DISABLED` | 2 |
| `0x40` | `DISALLOW_RETURN_TO_PREVIOUS_STATE` | Never set |
| `0x80` | `DISALLOW_RANDOM_TRANSITION` | Never set |
| `0x100` | `DISABLE_CONDITION` | 3,340, exactly the transitions with a null `m_condition` |
| `0x200` | `ALLOW_SELF_TRANSITION` | 75 |
| `0x400` | `IS_GLOBAL_WILDCARD` | 729, only in wildcard arrays |
| `0x800` | `IS_LOCAL_WILDCARD` | 1,167, only in wildcard arrays |
| `0x1000` | `FROM_NESTED_STATE_ID_IS_VALID` | 24 |
| `0x2000` | `TO_NESTED_STATE_ID_IS_VALID` | 642, only where the ID names a nested state |

`0x4000` is never set. The `0x100` match is the strongest evidence here. A bit
that is set on every transition with no condition object, and clear on every transition with one,
can only mean "do not evaluate the condition".

## Transition conditions

`hkbExpressionCondition` and `hkbStringCondition` hold their test as text. Havok compiles it at load
into a `SERIALIZE_IGNORED` member, so the file holds only the source text. The grammar was recovered
from the vanilla files. 429 of the 3,769 transitions name a condition, and every one fits:

```text
or         := and ( "||" and )*
and        := comparison ( "&&" comparison )*
comparison := unary ( ( "==" | "!=" | ">=" | "<=" | ">" | "<" ) unary )?
unary      := "!" unary | primary
primary    := number | variable | "(" or ")"
```

Examples from the data:

- `IsFirstPerson == 0`
- `(IsNPC == 0) && (iLeftHandType != 7) && (iLeftHandType != 12)`
- `(iWantBlock == 0) || (iLeftHandType == 7)`
- `!bIsSynced && !bIsRiding`
- `Speed >= fMinSpeed`, a variable against a variable
- `(staggerDirection < .25) || (staggerDirection > .75)`, a literal with a leading dot

There are no string literals, no arithmetic, no function calls, and no assignment. Every value is a
float, and a bare variable is true when it is not zero. That is how `!bBlendOutSlow` reads.

Text that does not parse, or names a variable the graph does not declare, blocks the transition. The
game removes tabs and newlines, then compiles the text once, all or nothing. Text that fails gives
no result, and a condition with no result is false. No part of it counts, not even a valid `||`
part.

One vanilla condition fails this way, in the game too:
`(staggerDirection < .25) || (staggerDirection > .75) || (staggerMagnitude > .3 , < .7)`. The comma
inside a plain parenthesis is an error, so that stagger transition never fires.

## Crossfades

`hkbBlendingTransitionEffect` fades the old state's pose into the new one over `m_duration`, shaped
by `hkbBlendCurveUtils::BlendCurve`. The vanilla player graph uses two curves, 389 smooth and 8
linear: smooth is `3t^2 - 2t^3`, and linear is `t`.

A null `m_transition` is a cut: the old state stops at once and raises nothing more. A zero
`m_duration` shows the new pose at once, but the old state runs for one more update, with its events
handled by the event mode below. 198 of the 397 blending effects in the vanilla player graph have a
zero duration. The clock runs after selection, so a transition that
starts in an update already shows one step of its crossfade. One that reaches its duration is
dropped, not drawn at a weight of exactly 1.

### Events during a crossfade

`m_eventMode` of the effect says which side takes part in events while the effect runs:

| Value | Meaning |
| --- | --- |
| 0 | The project's `m_defaultEventMode`, which is 2 in all 119 vanilla projects |
| 1 | Both sides |
| 2 | The old side is ignored |
| 3 | The new side is ignored |

Of 2,031 blending effects in the install, 1,871 have mode 0, 149 have mode 1, 11 have mode 2, and
none has mode 3.

An ignored side raises nothing that the graph, the sounds, or the scripts hear: no clip trigger, no
annotation, no modifier event, and no enter or exit event of a machine inside it. It receives
nothing either, so a machine inside it takes no transition. Its pose, clip times, and variables go
on. The rule covers every node below the ignored side, nested machines and referenced files too.
When
a transition interrupts a running blend, that whole blend is the old side. A transition of a state
to itself ignores nothing.

Example: an equip clip has a footstep mark in its last 0.2 s, and the graph leaves the equip state
0.3 s before the end with a blend of 0.2 s in mode 0. The mark is not heard.
