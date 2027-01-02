---
type: Game Behaviour
title: Actor state graph variables
description: "The variables the game writes into an actor behaviour graph, what the graph reports back, and how iState, hand types, attack timing, perk states, and drunk actors are encoded."
tags: [engine, animation, behavior, player]
---

# Actor state graph variables

The behavior graphs share more than movement with the game. The game tells them what the actor does:
an attack, a guard, a cast, where the camera looks. The graphs report back what the animation
allows: whether the actor may turn, equip, or is in a recoil. The movement variables are on the
[locomotion graph](locomotion-graph.md) page. Every name and direction comes from the install's
character graphs, read with the census of [HKX behavior graph objects](../formats/hkx-behavior.md).

## Hand selectors and the get-up type

The hand selectors list their children in the `iRightHandType` order: 0 unarmed, 1 to 4 one-handed,
5 two-handed sword, 6 two-handed axe, 7 bow, 8 staff, 12 crossbow. A sheathed weapon picks the
unarmed child. The `IsBeastRace` keyword is the default object `KWBR`. The pose matcher under
`iGetUpType` has three children: 0 reanimate, 1 get up, 2 swimming.

`iGetUpType` starts at 0, the graph's start value. The game writes the value when a get-up starts.
The game writes 2 when its body is deep in water, else 1:

1. If at least 0.875 of the actor's height is under water at its body root, it is 2.
2. Else the game looks for ground below the root, at most half the actor's height down. With no
   ground there, it is 2.
3. With ground, it is 2 when at least 0.875 of the height is under water at that ground, else 1.

A corpse raised by a Reanimate effect gets 0, and `GetUpBegin` starts. There is no water test. The
graph then plays `Reanimate.hkx` or `ReanimateFaceDown.hkx`, by how the corpse lies. Each clip is
5.83 seconds long, and its event `GetUpEnd` comes near 5.58 seconds. A script's `Resurrect` plays no
get-up clip: the graph is reset to its default state.

Example: a 128-unit actor lying on a lake bed 112 units under the surface gets up swimming.

## Drawn hands

The game turns what a hand holds into one number, and all four hand variables use it:

| The hand holds | Number |
| --- | --- |
| Nothing | 0 |
| A weapon with `DNAM` animation type 0 to 8 | That type: 1 sword, 2 dagger, 3 war axe, 4 mace, 5 greatsword, 6 battleaxe or warhammer, 7 bow, 8 staff |
| A crossbow (animation type 9) | 12 |
| A spell or a scroll | 9 |
| Any `ARMO`, such as a shield | 10 |
| Any `LIGH`, such as a torch | 11 |

A bow, a crossbow, or a two-handed weapon fills both hands, so both hands report its number. The
data depends on this. The idle `BowAttack` needs `GetEquippedItemType` of the left hand to be 7.
The `MT_LeftHandOverride` machine picks `MT_BowState` on a left value of 7,
`MT_2HM_State` on 5, `MT_2HW_State` on 6, and `MT_H2H_State` on 0.

The game writes these variables at fixed moments, the same way for the player and for an NPC.
Nothing writes them each frame.

| Variables | Written when | Value |
| --- | --- | --- |
| `iRightHandType`, `iLeftHandType` | The graph is created, the actor's 3D finishes loading, and at every equipment change, before an equip clip is chosen | The hand's number, sheathed or drawn. A sheathed NPC with a bow reads 7 and 7 |
| `iRightHandEquipped`, `iLeftHandEquipped` | A draw completes: the graph reports the moment the weapon reaches the hand | Each hand's own number |
| The same two | A sheathe completes, an instant forced sheathe, and when the actor is disabled or killed | 0 |
| `iMagicEquipped` | With the two above | 1 when a draw completes and either hand is [ready to cast](#the-magic-hand), else 0 |

The draw request itself writes no variable. It plays the [draw idle](#the-draw-idle).

An equipment change while the weapon is out rewrites both type variables at once. The two `Equipped`
variables keep their old values until the next completed draw or sheathe. There is one exception,
only while the actor rides. When the right hand held a physical weapon (1 to 7, 10, or 12) and now
reads 0, 8, 9, or 11, the game then sheathes at once: it plays the Action Sheath idle, puts the
weapons away, and writes 0 to both `Equipped` variables and to `iMagicEquipped`. A left hand that
changes to or from 10 or 11 plays an equip idle.

### The magic hand

`iMagicEquipped` does not follow the hand's number. A hand counts when it holds something the game
can cast:

| The hand holds | Counts |
| --- | --- |
| A spell or a scroll | Yes |
| A staff with an enchantment | Yes |
| Any other weapon whose enchantment is not "constant effect", such as a sword of fire | Yes |
| A weapon or a staff without an enchantment | No |
| A torch, a shield, or nothing | No |

The enchantment is the one of the `WEAP` record (`EITM`), else the one of that single item. Its
charge has no part in this. Example: a sword with fire damage gives 1, and its
`iRightHandEquipped` is still 1, the number of a sword.

### The draw idle

The player and an NPC draw in the same way: the game plays the idle that the tree of the default
object Action Draw picks for the actor. No event name is fixed. An NPC does this when it starts a
fight, follows a package that needs a drawn weapon, or gets a bound weapon. The tree has one branch
for each behaviour file, and the install's `IDLE` records give these events:

| Actor | Event |
| --- | --- |
| Humanoid on foot, and hagraven | `Magic_Equip` when `GetEquippedItemType` of the right hand is 8 or 9 (`DrawMagic`), else `WeapEquip` (`DefaultDrawWeapon`) |
| Humanoid on a mount | `MountedMagicDraw` sends `Magic_Equip`, `MountedDrawWeapon` sends `WeapEquip`, and `Mounted_NoDraw` sends `WeapSoloEquip` |
| Dragon priest | `Magic_Equip` |
| Many animals, such as a wolf, a bear, and a sabre cat | `combatStanceStart` |
| Dragon | `equip` |
| Draugr, giant, troll, and others | `weapEquip` |

Only the right hand decides for a humanoid. A sword with a spell in the left hand sends `WeapEquip`.
The event matters: after `WeapEquip` with a staff and an empty left hand, the graph stands in the
bare-fist state, and that state has no cast.

The Action Sheath default object does the same for the sheathe, with events such as `Unequip`,
`weapUnequip`, and `combatStanceStop`.

The game asks once for each draw. An attack, a stagger, or a walk does not make it ask again. It
asks again after a sheathe, after `weaponSheathe` from the graph, after the 3D was removed, and in a
new fight. There is no time limit on a draw that has begun. An animal counts as drawn almost at
once: its graph answers `combatStanceStart` with `weaponDraw` in the same or the next update.

When no idle plays, an NPC keeps the wish to draw and asks again on later updates. The player must
ask again. Swimming and sitting refuse the draw, except on a mount.

## Attack timing

The game gives the player's graphs three fixed values. They do not change with the attack or
with how long the attack key is held.:

| Variable | The player | A bandit NPC |
| --- | --- | --- |
| `attackPowerStartTime` | 0.366667 | 0 |
| `attackIntroLength` | 0 | 0 |
| `attackComboStartFraction` | 0.5 | 0 |

The NPC values stay 0 through its normal attacks, power attacks, and weapon draws.

Both actors use the same graph files, so the player's values come from the game, not from the graph.
In `0_master.hkx` the clip `DW1HM1HM_PowerAttackStab` takes `attackPowerStartTime` as its
`startTime`, so the player's dual-wield power stab starts 0.37 seconds into the clip.

## How `iState` is encoded

`0_master.hkx` declares one int32 variable per actor state, such as `iState_NPC1HM` and
`iState_NPCSprinting`. Each holds the number that `iState` takes for that state.

## Perk states

Two states are reached only inside the graph, from a perk's graph flag. The perk entry point Set
Boolean Graph Variable sets the flag. The names mislead: neither flag comes from the perk it is
named after.

| Flag | Set by the perk | Graph state | Tag |
| --- | --- | --- | --- |
| `bPerkQuickShot` | Ranger (`058F63`) | `BowAttackPerkQuickShot` | `iState_NPCBowDrawnQuickShot` |
| `bPerkShieldCharge` | Block Runner (`106253`) | `BlockShieldChargeState` | `iState_NPCBlockingShieldCharge` |

The Quick Shot perk (`105F19`) sets `bPerkQuickdraw`, which no graph of the install declares. Its
faster draw comes from its ability `PerkAbQuickShot`. `1hm_behavior.hkx` picks the start state of
`Bow_AttackRootBehavior` and `BlockBehavior` by the flag, so `bowAttackStart` or `blockStart` enters
the perk state directly. A sprint does not change the guard state. Each perk state runs a
`BSiStateTaggingGenerator` that tags its constant (16 and 17 in `0_master.hkx`).

The Shield Charge perk (`058F6A`) itself is no graph state. It gives the ability
`shieldChargeSpell`: a cloak of 6 feet and a 10 point Damage Stamina, both only while the player
sprints, blocks, and does not ride (`IsSprinting`, `IsBlocking`, `IsRidingMount`). See [magic
archetypes](../magic/archetypes.md#cloak-knock) for the knock it gives.

## Drunk actors

An actor is drunk while its graph is in the `MT_Drunk` state of `mt_behavior.hkx`. Two idle
records in `Skyrim.esm` move it there and back. Both name `Actors\Character\Behaviors\0_Master.hkx`,
with no conditions and no parent:

| Idle | Form ID | Event |
| --- | --- | --- |
| `IdleDrunkStart` | `0CEFD0` | `DrunkStart` |
| `IdleDrunkStop` | `0CEFD1` | `DrunkStop` |

`0_master.hkx` passes the event to `mt_behavior.hkx`. There the state machine
`DefaultOrDrunkBehavior` goes from `NonDrunkState` to `MT_Drunk` on `DrunkStart`, and back on
`DrunkStop`. Inside `MT_Drunk`, `DrunkStanding` plays `IdleDrunk.hkx` and its two turn clips, and
`moveStart` leads to `DrunkLocomotion`, which plays `IdleDrunk_Walk.hkx`. The machine's sync
variable is `iDrunkVariable`.

`MT_Drunk` runs the `BSiStateTaggingGenerator` `MT_Drunk_iStateGen`. While it runs, the graph
tags the value 15, which is the value of `iState_NPCDrunk` in `0_master.hkx`. The graph files
hold many such generators, for example `Sprint_iStateGen` and `BleedOut_iStateGen`.

## How the game picks `iState`

The rule holds for every actor, the player included: each running tagging generator pushes its value
with its priority, and the highest priority wins. With two tags of the same priority, the newest
wins. Before the first tag, `iState` keeps the graph's start value. When a tag starts or ends, the
value of the highest running tag is written. When the last tag ends, `iState` becomes 0, not the
start value. The start value of the human graph is 0 too. The game never writes `iState` itself, not
during a shot either. The graph's speed sampler reads `iState` as its table ([speed
data](../formats/speed-data.md)), and the movement type whose name matches the `iState_*` constant
sets the actor's speeds. The tags, read from the install's behaviour files:

| Tag | Value | Priority |
| --- | --- | --- |
| `MT_Drunk_iStateGen` | 15 (`NPCDrunk`) | 1 |
| `1HM_iStateGen` | 6 (`NPC1HM`) | 2 |
| `2HM_iStateGen`, `2HW_iStateGen` | 7 (`NPC2HM`) | 3 |
| `Bow_iStateGen`, `CrossBow_iStateGen` | 8 (`NPCBow`) | 4 |
| `Magic_iStateGen`, `MagicReady_iStateGen` | 9 (`NPCMagic`) | 5 |
| `Sprint_iStateGen` | 1 (`NPCSprinting`) | 7 |
| A normal attack | 12 (`NPCAttacking`) | 8 |
| A two-handed attack | 13 (`NPCAttacking2H`) | 9 |
| An NPC power attack | 14 (`NPCPowerAttacking`) | 10 |
| `MagicCasting_iStateGen` | 10 (`NPCMagicCasting`) | 11 |
| `Sneak_iStateGen`, `MT_Sneak_iStateGen` | 2 (`NPCSneaking`) | 12 |
| A bow or crossbow attack or reload | 3 (`NPCBowDrawn`) | 13 |
| A quick shot | 16 (`NPCBowDrawnQuickShot`) | 14 |
| `BlockDefault_iStateGen`, `MagicBlock_iStateGen` | 4 (`NPCBlocking`) | 15 |
| A shield charge | 17 (`NPCBlockingShieldCharge`) | 16 |
| `BleedOut_iStateGen` | 5 (`NPCBleedout`) | 17 |
| `sneakBowQuickShot_iStateGen` | 2 (`NPCSneaking`) | 22 |

The player's power attacks tag 12, not 14. Nothing sets 11 (`NPCHorse`): no behaviour file tags it.

The horse graph starts at 60 and has four tags. A rider, the player or an NPC, runs the horse
behaviour inside its own graph, in first and third person. So the rider's `iState` has the same four
values:

| The horse | `iState` of the horse and of the rider |
| --- | --- |
| Stands, walks, or trots | 60, a real tag |
| Sprints | 61 (`HorseSprint`) |
| Jumps or falls | 62 (`HorseFall`) |
| Swims | 63 (`HorseSwim`) |

After `DrunkStop` the actor stays drunk until the blend out of `MT_Drunk` ends, because the tagging
generator runs as long as the old state is blended in. In the vanilla data nothing plays the two
idles. No `PACK`, `SCEN`, `QUST`, or `NPC_` record names them, and no script in `Skyrim - Misc.bsa`
sends `DrunkStart`. Tavern drunks such as the ones of `FavorJobsDrunksFaction` walk normally in the
game as well. A mod reaches the state with `PlayIdle(IdleDrunkStart)`
(<https://ck.uesp.net/wiki/PlayIdle_-_Actor>) or `Debug.SendAnimationEvent(akActor, "DrunkStart")`
(<https://ck.uesp.net/wiki/SendAnimationEvent_-_Debug>). The animation variable list names
`iState_NPCDrunk` "Sets actor in a drunk state"
(<https://ck.uesp.net/wiki/List_of_Animation_Variables>).

A save keeps the active states, the clip times, and the graph variables of actors at the High [AI
level](../ai/ai-process-levels.md), and a load restores them. So a nearby drunk actor is most likely
still drunk after a load. It is no longer drunk when it unloads or falls below the High level.

## When a graph stops

- Death does not stop the graph, as far as was found. It stays as long as the body is loaded. A
  corpse accepts only the actions for the ragdoll, the get-up, and the graph reset. A corpse that a
  plugin places dead goes to the ragdoll at once when its body loads.
- The graph of a loaded corpse goes on giving the actor its position and heading ([where a ragdoll
  is](../physics/ragdoll.md#where-a-ragdoll-is)).
- An unload throws the state of an actor's graph away, and the next load starts a new graph. Other
  references keep the state in their saved data ([what a save
  keeps](idle-runtime.md#what-a-save-keeps)).
- A read of a graph variable on an actor that is not loaded gives 0, with no error.

## How `iCombatStance` is encoded

`iCombatStance` is 1 while an animal stands ready to fight. The game never writes it. The graph sets
it itself, with two rules:

| Starts on | Ends on | While it runs |
| --- | --- | --- |
| `combatStanceStart` | `combatStanceStop` | Sets `iCombatStance` to 1, and sends `weaponDraw` once |
| `combatStanceStop`, and at the start of the graph | `combatStanceStart` | Sets `iCombatStance` to 0, and sends `weaponSheathe` once |

The value picks the start state of the standing, walking, and backward parts. So a wolf goes back to
its combat stance after an attack or a stagger, with no new event. In a horse graph, 0 starts
`NonCombat` and 1 starts `Combat`.

- These graphs have both rules: wolf and dog, bear, cow, deer, goat, horker, horse, mammoth, sabre
  cat, skeever, mudcrab, scrib, and the riekling's boar. It does not matter whether the animal is
  ridden.
- The graph file `hmdaedra` of `Dragonborn.esm` uses `weapEquip` and `weapUnequip` in place of the
  two events.
- The graphs of the chicken, hare, chaurus, dwarven spider, and slaughterfish only test the value.
- The graph of a humanoid only declares it.
- In a new graph the value is 0, and the first update sends `weaponSheathe`. The game then counts
  the weapon as not drawn, so an animal that is still in a fight gets a new draw request.

## Outputs the graph publishes

The graph writes these through `BSIsActiveModifier`, a state machine's `isActive` or
`currentStateId`, a sync variable ([behavior state machines](behavior-state-machines.md)), or an
expression assignment. The game uses only some of them:

| Variable | Use by the game |
| --- | --- |
| `bAnimationDriven`, `bAllowRotation` | Read every frame, for the player and NPCs. Both false: the game moves and turns the actor. `bAllowRotation` true: the clip moves it, and the clip's turn is added to the turn of the game or the controls. Only `bAnimationDriven` true: the clip moves and turns it. The combat movement of an NPC and the exit from furniture also wait while the clip drives. The game moves an actor with no graph |
| `bEquipOK` | Read only when an NPC changes equipment in combat. False means wait. The NPC also waits when the same slot changed a short time ago. The graph sets it false in a stagger or a recoil |
| `IsAttackReady` | Read only by NPC combat, never for player input. It must be true to start an attack, a bash, or a power attack when no attack runs. During an attack the "next attack" point of the clip counts instead. Bows and crossbows use their own state |
| `bIsSynced` | True while the actor is also in a real running pair: the paired animation moves the actor, and every new action is refused. Without a pair it does neither |
| `bIsSynced`, `bSpeedSynced`, `bDisableInterp` | Each one turns off the smoothing by distance |
| `bSpeedSynced` | True: the actor's speed is the graph's `Speed` times its scale |
| `iSyncIdleLocomotion` | The game writes it for every actor: 1 when a movement start is tried, 0 when a stop is tried, also when the try is [refused](locomotion-graph.md#a-refused-idle). It reads it back after an instant idle stop, to start the movement again. A rider gets a copy from the mount, with `HorseSpeedSampled` |
| `IsRecoiling`, `IsEquipping`, `IsUnequipping`, `IsStaggering`, `bNoStagger` | Never read by the game. Only the graphs use them |

For the player, `bAnimationDriven`, `bAllowRotation`, and the motion come from the graph of the view
in use. [Clips that move and turn an actor](clip-driven-movement.md) says what the controls and the
camera still do.

## Variables left unwritten

Many names on the Creation Kit list are tuning values. The graph file gives them a non-zero
start value, such as `fMinSpeed`, `TurnMin`, `RotMax`, `SpeedAcc`, `PitchAcc`, `PitchThresh`,
`iCharacterSelector`, and `iSyncTurnDirection`. No script reads them.

The game leaves two names from the list at the graph's value:

- `weapChangeStartFraction` reads 0 on the player at rest, and stays 0 on a bandit while it
  draws its weapon.
- `IsInCastStateDamped` stays 0 on a mage bandit through a whole cast, while `IsCastingLeft`
  is 1 and `iState` is `iState_NPCMagicCasting`. `IsInCastState` stays 0 too.

Perk flags such as `bPerkQuickShot` come from the perk entry point Set Boolean Graph Variable
([perk states](#perk-states)).
