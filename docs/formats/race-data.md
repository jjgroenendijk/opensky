---
type: File Format
title: Race data in the game
description: How the game uses the RACE DATA values and flags: lengths, rates, biped objects, and the flag bits.
tags: [format, plugin, actors, race]
---

# Race data in the game

The `RACE` `DATA` layout is on [actor records](actors.md#race). This page says how the game uses
each value.

How the game uses the `DATA` values. Each length below is in game units and is multiplied by the
actor's scale.

- Unarmed reach: an actor with no weapon, or with the built-in fists, reaches this far. It is not
  multiplied by `fCombatDistance` and never combines with a weapon's reach. `NordRace` reaches 96
  units unarmed ([melee combat](../engine/melee-combat.md#reach-and-the-hit-volume)).
- Acceleration, deceleration, and angular acceleration: each is the time in seconds to reach run
  speed, to stop from it, or to reach the full turn rate
  ([movement types](movement-types.md#acceleration)). A larger value ramps more slowly.
  In combat pathing the rates are multiplied by `fCombatPathingAccelerationMult`,
  `fCombatPathingDecelerationMult`, or `fCombatPathingRotationAccelerationMult` (2 each), which
  halves each time. The combat turn speed is at least 2.25 on the normalized scale, which is
  1.25 times rotate in place run.
- Angular tolerance, in degrees: how close the actor must turn toward a point before it faces it.
  With a ranged weapon type, `fAIUseWeaponToleranceDegrees` replaces it.
- Aim angle tolerance, in degrees: the combat aim tolerance is the larger of this and
  `fCombatAngleTolerance` (1), turned into radians. An actor turning to aim at its combat target
  uses it with the angular acceleration above: its turn speed is 2.25, and its angular factor is
  `fCombatPathingRotationAccelerationMult` (2) divided by the race's angular acceleration. When
  the aim asks for it, the behaviour graph float `AimHeadingMax`, in degrees, can raise the
  tolerance; it never lowers it. With no aim target, the aim request ends.
- The firing waits for the aim. A ranged attack is held until the target is inside
  `fCombatRangedProjectileFiringArc` (30 degrees); the check runs every 0.25 seconds, and the
  attack is given up after `fCombatRangedAttackMaximumHoldTime` (10 seconds). A spell uses
  `fCombatMagicProjectileFiringArc` (30 degrees). A melee attack is picked only while the target
  is inside the attack's strike angle times `fCombatAttackStrikeAngleMult` (0.67). So an actor
  turns in place and waits; it never fires early.
- Flight radius: while the actor flies, its path requests use this radius times the actor's
  scale (reference scale times `NAM6` height). When it does not fly, or while it lands, the
  character controller's radius is used.
- Shield biped object: the worn armour in that slot is the actor's shield, which the `IsShieldOut`
  condition and the combat equip logic use. A left-hand weapon or a torch is placed in that slot,
  and the equipment update marks the left hand as holding the shield. Body biped object: the
  worn armour in that slot is the actor's body armour; -1 is none. When the player is hit and
  does not block, each worn non-clothing armour with a rating above 0 counts once, except the
  shield, and the body piece counts twice, as light or heavy. A random `r` in 0 to 5 then picks
  the skill: Light Armor when `r` is below the light count, else Heavy Armor when it is below
  light plus heavy, else none. The skill use is the damage. Example: a heavy cuirass and light
  boots count 2 heavy and 1 light, so Light Armor gets the use one time in 5 and Heavy Armor two
  times in 5. An NPC gains no armour skill use when hit. A blocked hit gives Block skill use
  instead, `blocked * fWeaponBlockSkillUseMult + fWeaponBlockSkillUseBase` (1 and 0). Head and
  hair: when the race menu opens, the game takes off every worn armour that covers the player
  race's head or hair slot, and every weapon, and puts them all back on when the menu closes.
  No head rebuild reads them. A menu keeps its own copy of the player race's head, hair, body,
  and shield slots; nothing is saved. A severed head is built only when the worn items do not
  cover the race's head slot, else it is hidden, and its hair parts are hidden when the hair slot
  is covered ([ragdoll](../engine/ragdoll.md)). Most creature races have -1 and -1;
  `DefaultRace` has 0 and 1, and `RedguardRaceChild` has hair 0.
- The male and female weights, and the two bytes after the skill pairs, have no known reader.

More `DATA` flags:

| Bit | Effect | Vanilla races |
| --- | --- | --- |
| `0x8` | The movement controller tilts the body front and back to the ground | Four-legged animals |
| `0x10` | The movement controller tilts the body left and right to the ground | Mudcrab, spiders, mammoth |
| `0x20` | No live reader | Ice wraith, magic anomaly |
| `0x200` | The actor cannot move, and its AI does not move it. Setting its heading adds the X turn into Z | `dunMiddenEmptyRace` |
| `0x400` | Another character's controller never pushes this one | Dragons, `DLC1LD_ForgemasterRace`, `DLC2GhostFrostGiantRace`, `DLC2MiraakRace` |
| `0x800` | In combat, a swimming race (`0x40`) with this bit swims only while its combat state says so (below) | |
| `0x8000` | Head tracking through the behaviour graph ([head tracking](../engine/head-tracking.md)) | |
| `0x10000` | Spell aim follows the magic node's orientation | |
| `0x40000` | The body uses layer 33 `BIPED_NO_CC` instead of 8 `BIPED` | Dragons, ice wraith, witchlight, swarm, magic anomaly, soul wisp, spriggan swarm, spectral dragon |
| `0x80000` | Health regenerates at the full rate in combat ([actor values](../engine/actor-values.md)) | Trolls, werewolf |
| `0x100000` | The actor never opens doors | |
| `0x200000` | The player may talk to the actor, unless overridden | |
| `0x800000` | The player may pickpocket the actor ([pickpocket](../engine/pickpocket.md)) | |
| `0x1000000` | A non-player actor gets the proxy character controller | `DragonRace`, `DragonBlackRace`, `DLC2DragonBlackRace`, `DLC1UndeadDragonRace`, `AlduinRace`, `UndeadDragonRace` |
| `0x4000000` | A race change rebuilds the head parts and adds the race's default head parts | |
| `0x8000000` | A race change rebuilds the head parts from the race | `WerewolfBeastRace` |
| `0x20000000` | A new membrane shader never matches an earlier one on the actor | |
| `0x40000000` | The actor may dual wield | |
| `0x80000000` | The actor's paths avoid roads | Mammoth, giant |

What the flags do in detail:

- `0x100000`: the AI door check refuses every door at once. Without the flag, the actor may open
  a door; a locked one needs the key, or enough Lockpicking for the lock level. Its path
  requests then also allow doors.
- `0x80000000`: the actor's path requests carry an "avoid roads" flag. A road is a navmesh
  triangle with the preferred flag `0x40`. Without the request flag, a step inside preferred
  triangles costs `fPreferredTriangleMultiplier` (0.01) times its length, and a step that crosses
  into one costs 1 times. With it, a step inside costs `fAvoidPreferredTriangleMultiplier` (3)
  times and a crossing `fAvoidPreferredTriangleCrossingMultiplier` (10) times. So roads become
  costly, not closed. Water triangles use 4 and 5 in the same way. Example: 100 units along a
  road cost 1 for a wolf and 300 for a mammoth.
- `0x800` and swimming. An actor can swim when a certain actor flag is set, or its race has
  `0x40` (swims) without `0x100` (walks) and without `0x80` (flies). Any other swimming race,
  out of combat, swims only when its current package has Allow Swimming (`PKDT` `0x40000`), as
  follower and escort packages do. In combat with a combat
  controller, a race with `0x40` and without `0x800` swims; a race with both swims only while
  its combat state flees. The combat flee behaviour turns that on. In combat without a combat
  controller, `0x40` alone decides.
- `0x800000`: a sneaking player facing a living actor that is not a teammate gets the prompt
  "Pickpocket", and activation opens the pickpocket menu. Without the flag a sneaking player gets
  no prompt. A player who does not sneak, or a teammate, gets "Talk" when the actor can talk
  (`0x200000`).
- `0x40000000`: a weapon may be equipped in either hand. In combat, with the combat style's
  dual-wield flag, the left-hand slot choice becomes the either-hand slot.
- `0x10000`: a spell's start point is always the cast node's world position, or without a node,
  the actor's position plus 0.7 times its bound height. With the flag and a node, the aim
  direction follows the node's pitch and heading; otherwise the aim uses the actor's aim pitch
  (angle X minus `AimHeadingCurrent`) and its heading. Continuous and beam projectiles use the
  same rule each frame. In the combat magic and shout checks, the flag makes the firing arc
  `max(fCombatMagicProjectileFiringArc, headTrackAngle * fCombatShoutHeadTrackingAngleMult)`, 30
  and 0.9, or 0.5 while moving, capped at `fCombatShoutMaxHeadTrackingAngle` (180).
- `0x40000`: the body layer applies when the character controller is built and when the actor
  gets up. A ragdolled or dead actor uses layer 32 `DEADBIP` either way. The activation cast does
  not meet `BIPED_NO_CC`, so only the controller body of such an actor can be picked
  ([interaction](../engine/interaction.md#actors)). Other characters' controllers do collide with
  it, while they pass through `BIPED`.
- `0x1000000`: the proxy controller is the kind the player gets, instead of the rigid-body
  controller. The player, or `bUseCharacterRB:HAVOK` at 0, gives every actor the proxy kind. Both
  kinds push a character they touch by the same rule; the flag does not stop the push
  ([character contacts](../engine/character-contacts.md)).
- `0x400`: set on the character controller when it is built, and never changed. A controller with
  the mark is never pushed. Dragons do not push each other only because both have it.
- `0x20000000`: when a shader effect starts on an actor, each running shader effect that
  matches it ends first, so the new one replaces it. A match has the same effect shader `EFSH`,
  the same target, and is not already finishing, and the target's race lacks `0x20000000`. With
  the flag, both effects run. Example: two fire spells with the same membrane hit a bandit one after
  the other; the second membrane replaces the first instead of drawing over it.
- `0x4000000` and `0x8000000`, on a race change. Switching back to the stored original race
  restores it and clears the switched state. A new race with neither flag keeps the actor's own
  head parts and rebuilds them for the new race. A new race with either flag starts the head part
  list from the new race's default head parts for the actor's sex. With `0x4000000` (overlay),
  the actor's own head parts are then added on top; with only `0x8000000` (override), only the
  race's parts are used. The original race is kept for the switch back. Example: a werewolf
  change to `WerewolfBeastRace` (`0x8000000`) shows only the werewolf head, and the change back
  restores the player's own face.
- `0x20`: its only reader is a shadow check that nothing calls.
- `0x40000000` also restores the crossbow bit of an old `VNAM`, and in combat turns a right-hand
  staff or unarmed slot into either hand ([actor records](actors.md#other-race-fields-in-the-game)).
- `0x10000000`: besides picking up items, a disarmed actor may pick up a weapon in combat.
- `0x2000` with `0x4000`: a hit on the actor leaves no decal.

The ground tilt of `0x8` and `0x10` leans the body about its own right axis (front and back)
and its own forward axis (left and right), after the heading. An upright body takes the ground
normal in its own frame: the roll target is `-normal.x` and the pitch target is `normal.y`,
each used directly as an angle in radians and clamped to plus or minus 0.820 (47 degrees).
Example: a normal with `x = -0.2` gives a roll of 0.2 radians (11.5 degrees). A long body, such
as a horse, measures the ground with four probe rays instead. Each update moves the tilt
min(1, 10 × frame time) of the way to the target; only a far actor on the navmesh moves 30% of
the way. Moving or turning restarts a 5-second timer. The tilt updates only while it runs and
is held as it is after. [Actor tilt](../engine/actor-tilt.md) has the whole rule. Flags 2:

| Bit | Effect | Vanilla races |
| --- | --- | --- |
| `0x1` | Velocity-obstacle steering ([velocity obstacles](../engine/velocity-obstacles.md)), while the INI setting `bUseVelocityObstacles:Pathfinding` is on, which is its default. An actor without a race steers so too | `DefaultRace`; Nord, Imperial, Redguard, Orc, High Elf, Wood Elf, Khajiit, and Argonian, with their vampire and child races (not Breton or Dark Elf); draugr, skeletons, trolls, giants, atronachs, spriggans, hagravens, dwarven machines, frostbite spiders, mudcrabs, werewolf, werebear, and many DLC races. Not horses, dogs, wolves, or dragons |
| `0x2` | An actor with Aggression 0 and Confidence 0 that would start combat flees from the target instead, unless it has a combat override package or already flees. When the player hits such an actor while it flees and it is not a teammate, it joins the player's combat group | `ElkRace`, `GoatRace`, `CowRace`, `HareRace`, `GoatDomesticsRace`, `ChickenRace`, `DeerRace`, `WhiteStagRace`, `FoxRace`, `DLC1DeerGlowRace`, `DLC2ExpSpiderPackmuleRace`, and two Creation Club pet races |
| `0x8` | A ridden mount at the high or middle-high process level skips its own AI update (package, movement, and combat) and runs a built-in package the rider drives. A mount with the `ActorTypeHorse` keyword, or one whose rider gets on or off, does the same. Any other ridden mount, such as a dragon, runs its whole AI. The bit is read from the mount's race, whoever the rider is | None |
| `0x10` | A ridden mount without the `ActorTypeHorse` keyword may start combat only with this flag; one with no race never does. The rule looks only at the mount and its rider, not at the target. It refuses while the rider is the player on a flight to a fast-travel marker, and while the player gets off. A horse never starts combat while ridden | `DragonRace`, `DragonBlackRace`, `DLC2DragonBlackRace` |

The `ActorTypeHorse` keyword, or the default object "Keyword - Mount" (`DOBJ` `MNT2`,
`DLC2DragonMountKeyword`), marks an actor as a mount when it loads. `ActorTypeMount` does not.
The `0x8` and `0x10` rules need that mark and a rider.

## What OpenSky does with them

- Flight radius: a flying actor's path curve starts with a lead point two radii ahead, and its
  goal stays one radius above the ground ([dragon flight](../engine/dragon-flight.md#the-flight-path)).
- Shield and body biped objects: the armour skill roll leaves out the armour in the race's
  shield slot and counts the armour in its body slot twice. A race with -1 has no such slot.
- Head and hair biped objects: the race menu takes off the armour over either slot, and
  everything held in a hand, while it is open, and puts them back on when it closes. A cut
  head is not built while armour covers the head slot, and loses its hair while armour covers
  the hair slot.
- Flags 2 `0x2`: a fleeing actor of such a race with Aggression 0 and Confidence 0 turns on the
  player at the player's first hit, with no friendly-fire allowance.
- Flags 2 `0x1`: a walker of such a race, or of no race, steers round moving actors by velocity
  obstacles while the `bUseVelocityObstacles` switch is on
  ([velocity obstacles](../engine/velocity-obstacles.md)).
- Flags 2 `0x8`: a ridden mount of such a race, or with `ActorTypeHorse`, is driven by its
  rider. Any other ridden mount, such as a dragon, keeps its own flight.
- Flags 2 `0x10`: a ridden mount starts combat only with this bit, never with `ActorTypeHorse`,
  and never while the player gets off. The ridden dragon's attack order and its own choice of
  the next enemy pass this check ([aggro radius](../engine/aggro-radius.md)).
- `0x1000000`: a walker of such a race keeps its push contacts at the proxy tolerance of 0.05
  Havok units, not 0.1 ([character contacts](../engine/character-contacts.md)).
  `openskycli game state actors` shows `controller` as `proxy` or `rigidBody`.
- `0x80000000`: the actor's path requests avoid roads, with the two cost factors above
  ([navigation](../engine/navigation.md#search)).
- `0x8000`: a walking actor with no look target looks along its path
  ([head tracking](../engine/head-tracking.md#the-path-point)).
- `0x40000`: `openskycli game state furniture <ref>` reports layer 33 for a standing actor of
  such a race ([furniture](../engine/furniture.md#sitting-down-and-standing-up)).
