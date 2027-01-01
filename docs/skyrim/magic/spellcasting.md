---
type: Game Behaviour
title: Spellcasting
description: Where spells come from, reading a tome, which hands a spell takes, the fire-and-forget and concentration casts, dual casting, staffs, abilities and powers, cast cues, and spell cost.
tags: [engine, magic, casting, spells, papyrus, conditions]
---

# Spellcasting

The caster knows spells, readies one to a hand, and casts it.

## Where spells come from

1. The two start spells, Flames and Healing. The `SPIT` "PC Start Spell" flag is not how this works:
   in the whole vanilla load order it is set on exactly one record, `PCHealRateCombat`. The
   `SPLO` list of the player's own `NPC_` record names Flames, Healing, and `PCHealRateCombat`. So
   the player knows them from the first moment, with no script.
2. An actor's own `SPLO` list, on its `NPC_` and its `RACE`. A vanilla
   race's list is its racial ability and its greater power. `NordRace` has `RaceNord` and
   `PowerNordBattleCry`.
3. Reading a spell tome, and any other spell added in play.

At a race change the player keeps the spells of the `NPC_` record and the added spells. The
abilities of the old race end, and its spells and power are gone, because the list is read from the
present race. The abilities of the new race are added.

## Reading a tome

UESP's Books page states the teaching rule: "Spell Tomes: opening the book for the first time
teaches you a spell". The BOOK format page records a mark on the `DATA` flag byte: "0x08 - Read
([verification needed] not used in static game data, flag in save game data for already read
books?)". The question mark is the wiki's own.

So reading adds the taught spell and records the book as read, and the mark stops a second reading
from teaching again. The tome stays in the inventory: neither source says it leaves. The mark is per
reader, because that is the only reading that works when an NPC picks up the book. The spell comes
from `BOOK` `DATA`'s "teaches" field, read when flag `0x04` is set.

A tome whose spell the reader knows already teaches nothing. The HUD shows `sAlreadyKnown`
("You already know") followed by the spell name and a full stop, for example "You already know
Healing.".

## Readying a spell to a hand

The hands a spell takes come from its `ETYP`, walked through the [EQUP
graph](../formats/shouts-equip-slots.md) like a weapon's. One distinction matters here: `BothHands`
and `EitherHand` name the same two parents and differ only in the `DATA` "use all parents" byte.

| Reading | Meaning |
| --- | --- |
| Fixed hands | Every hand it names, at once |
| Choice of hands | One of them, the equipper picks |
| No hand | A slot that takes no hand, such as Voice or Potion |

When the player names no hand, a spell for either hand goes to the
[default hand](../items/hands.md#the-hand-of-each-input).

In the install, over 300 spells resolve to a hand. A few do not: `WerewolfChangeFX`,
`DLC1VampireChangeFX`, and the `DLC2VoiceElementalFury` set are typed as spells but use Voice or
nothing, because a script or a shout applies them. Most powers resolve to no hand. A power belongs
on the shout button. A script's `EquipSpell` does not test if the actor knows the spell, and it puts
a power into the voice slot whatever source it names. The Creation Kit wiki says instead that an
unknown spell is given to the actor, and the running game has not confirmed either
([equipping](../scripting/papyrus-spell-natives.md#equipping)).

The race's `VNAM` never stops a spell or weapon type being readied, and no message shows. The
combat AI only considers spells, scrolls, and staffs whose `ETYP` passes the race's `QNAM` slots
([actor records](../formats/actors.md#other-race-fields-in-the-game)).

## The cast

The charge time comes from the effects, not from `SPIT`. Without the manual-cost flag it is the
largest MGEF casting time (`DATA` `0x30`) of the spell's effects. An effect whose MGEF has flag
bit 24 does not count, and a spell with no effect that counts charges in 0 s. Only a spell with
the manual-cost flag uses its `SPIT` charge time. Example: a spell with two effects of casting
time 0.5 and 1.2 charges for 1.2 s, whatever its `SPIT` says. The release follows the behaviour
graph, as a
shout does ([casting cues](#casting-cues)).

Fire and forget:

1. Begin resolves the readied spell and checks every refusal. A hand's charge starts when the caster
   hears the [begin-cast event](casting-graph.md#a-fire-and-forget-cast) of its graph. A spell with
   no charge time is ready at once then.
2. The charge builds up to the charge time $`T`$. The cost $`C`$ is taken evenly during it, so the
   player's bar falls smoothly. An update of $`\Delta t`$ takes $`C \cdot \Delta t / T`$, and the
   last one takes only what is left. Before each payment the part that is still to pay must be
   there.
3. The release of a full charge applies the effects at the spell-fire event. Nothing more is tested
   or taken.

The same rules hold for the player and for NPCs:

| Moment | What happens to the cost |
| --- | --- |
| Begin | The whole cost must be there |
| Fully charged and held | All is paid. Holding costs nothing more |
| Button let go too early | The cast breaks off. The paid part comes back at once |
| The graph event `InterruptCast` on an actor that is not staggered, such as at the start of a swim | The paid part comes back, also after a full charge, until the spell has left |
| Equipping another spell, the graph event `weaponSheathe` when the magic is put away, a refused release, or the player starting a dialogue | The same |
| A stagger. The graph sends `InterruptCast`, but `IsStaggered` is 1 then | The paid part is lost |
| Less magicka than is left to pay | The cast breaks off. The paid part is lost, and no message shows |
| A script's `InterruptCast`, the start of a wait or a sleep, a death, or a reset of the actor | The paid part is lost |
| The actor leaves the High level or is made unconscious, or the player is stopped for an arrest or a caught pickpocket | The paid part is lost [likely] |
| A charge time of 0 | The cost is tested and taken when the spell leaves |
| God mode, or a free cast | Nothing is paid |

The paid part comes back only for a fire-and-forget spell with a charge time. Concentration spells
give nothing back. The player's sheathe button does not stop a cast. `weaponSheathe` comes one graph
update later, and until then the charge goes on and is paid.

Magicka does not regenerate while a hand or the voice charges, holds, or casts. A staff pays the
same way from its charge. A scroll pays nothing: it is used up at the spell-fire event.
It gives no skill experience, and it cannot be dual cast. The perk entry points for magnitude,
duration, and area count for it as for a spell. Its casting noise is that of a spell.

Concentration: begin starts the held cast. The cost is taken continuously ($`C \cdot \Delta t`$)
from the spell-fire event on, so the bar moves smoothly. One effect is kept alive on the target:
every 0.25 seconds the game finds it again and sets its elapsed time back to 0, and no second effect
is added. An aimed spell uses its projectile's own relaunch interval when it has one. The magnitude
counts per second, as $`\mathrm{magnitude} \cdot \Delta t`$ in each frame. So a flame of 8 takes 8
health in one second of steady contact, not 32. The effect of a self spell ends with the cast. That
of an aimed or touch spell goes on for its duration and its taper ([held spells](held-spells.md)). A
held heal starts healing when it starts costing. The `SPIT` cast duration is a minimum: a release
inside it keeps the cast going until it ends. When magicka runs out, the cast ends with the
insufficient magicka refusal and takes what was left.

## Dual casting

With a dual casting perk, one spell in both hands can be cast as a single stronger effect. With the
vanilla values it has 2.2 times the effect for 2.8 times the cost.

- The same spell must be readied in both hands, and the second hand must begin within 0.05 s of the
  first ([casting graph](casting-graph.md#a-dual-cast)).
- The first press is held back only when the two hands could dual cast: both have the same spell,
  no cast is running, and `Can Dual Cast Spell` gives a value above 0. It must be a real spell, not
  a staff or a scroll. With two different spells, or without the perk, each hand starts at once.
- A tap shorter than 0.05 s while the press is held back casts nothing: the press is dropped, and
  only the release goes on.
- A perk must pass `Can Dual Cast Spell` for the spell. This is tested for the player only
  ([NPC casting](../combat/npc-casting.md#dual-casting)). Each vanilla school perk, such as
  `DestructionDualCasting`, sets it to 1 when `EPMagic_SpellHasSkill` names its school. Without
  such a perk, the two hands stay two casts.
- The first hand leads. The second only holds the spell, so the cast pays and applies once. Letting
  go of either hand releases it.
- The cost is `fMagicDualCastingCostMult` (2.8 in `Skyrim.esm`) times one cast, plus a base of 0.
  The charge time is `fMagicDualCastingTimeMult` (1) times one charge, plus a base of 0.
- Each entry's magnitude is multiplied by `fMagicDualCastingEffectivenessBase` (2.2) when its MGEF
  has Power Affects Magnitude, and its duration when it has Power Affects Duration. A spell with
  the `SPIT` flag No Dual Cast Modifications keeps its entries as authored.
- The skill use is that of one cast.
- The effectiveness is 0 times the spell's cost plus `fMagicDualCastingEffectivenessBase`, so it is
  always 2.2 with the vanilla values.
- The MGEF dual-cast scale (`DATA` `0x70`) is the size of the projectile and of the explosion of a
  dual cast; a single cast uses 1. The explosion radius grows with it.
- The MGEF dual-cast data (`DATA` `0x6C`, a `DUAL`) counts only for a dual cast. Each link it sets
  replaces the effect's own projectile, explosion, hit shader, hit-effect art, and impact data set.
  A `DUAL` projectile keeps scale 1 unless its inherit-projectile-scale flag (`0x02`) is set, and a
  `DUAL` explosion unless its inherit-explosion-scale flag (`0x04`) is set.

Example: an effect with a dual-cast scale of 1.5 and an explosion of radius 200. A dual cast flies
a projectile half again as large, and its blast reaches 300 units.

## Staffs

A staff casts its enchantment like a spell. It uses the staff's charge and not the caster's magicka.
So a staff cast:

- casts the staff's `ENCH` as a spell, with the enchantment's casting type, delivery, charge time,
  and cost. As for a spell, the charge time is the largest MGEF casting time of its effects, and
  only a manual-cost enchantment uses its `ENIT` charge time. Any other kind of enchantment has a
  charge time of 0. For example `StaffEnchParalyze` is fire-and-forget, aimed, 0.5 s to charge, cost
  300.
- pays from the staff's charge, not magicka. A staff with too little charge fails with
  `sMagicCastInsufficientItemCharge`, as an enchanted weapon does. An unmetered staff never runs
  dry.
- costs less with a higher skill in the enchantment's school. At skill 100 the player gets about 1.7
  times the uses, from the
  [skill multiplier](#skill-and-cost) below; an NPC that holds the staff uses the NPC formula. Each
  effect's base cost is lowered by the caster's skill in that effect's school, and the costs are
  added. A manual-cost enchantment costs its authored cost, which skill does not change. Then the
  caster's `Mod Spell Cost` perk entry point applies, as for any magic item that has a caster,
  when the perk's own conditions pass.
- gives no skill experience, and cannot be dual cast.

### Which hand holds a staff

The menu sends the hand of the button that was pressed. When the `ETYP` slot has parent slots and
does not use all of them, the pressed hand is used. This is the case for `EitherHand`. Else the
slot's own hand is used. But a weapon with `RightHand` or `LeftHand` also takes the pressed hand
when the actor's race has the Can Dual Wield flag. So the player can hold any one-handed staff in
the left hand. In the masters, 88 weapons have "Staff" in the editor ID: 70 use `RightHand` and 18
use `EitherHand`. An NPC of a race without the flag holds a `RightHand` staff only in the right
hand.

## What refuses a cast

A player refusal also shows a HUD notice from a string setting: `sMagicCastInsufficientMagicka`
or `sMagicCastPowerUsed`, or `sMagicCastInsufficientItemCharge` for a staff. While a shout runs, a
new press of a hand with a spell or scroll is refused with `sMagicCastCastWhileShouting`; one with a
staff is not. A shout begun during a cast shows
`sMagicCastShoutWhileCasting`. A self Invisibility spell begun while the other hand casts is
refused with `sMagicCastMultiCast`. A refusal without a notice shows
`sMagicCastOKText`, which is empty in the install, so nothing appears. The notice shows once per
press, not each frame of a held cast. `sMagicCastRangedUnderwater` is never shown.

A casting player stops the regeneration of only
magicka; health and stamina keep going. An NPC follows `bRegenNPCMagickaDuringCast`, which is false
in `Skyrim.esm`, so it stops too ([regeneration](../progression/actor-value-store.md#regeneration)).

## Abilities and powers

An ability (`SPIT` type ability) is not cast. The actor has it. Vanilla gives most ability entries
zero duration, meaning "as long as the actor has it".

A greater power works once per game day, and a second cast that day is refused. Lesser powers have
no limit.

## The voice slot

An actor has one voice slot. It holds one shout, one greater power, or one lesser power, and a new
one replaces the old one. Any other kind of spell is refused there. A spell goes to the voice slot
when its `ETYP` is the Voice slot. The menu's equip button for either hand gives the same result,
because the Voice slot has no hand to choose from. Equipping sends the unequip event of the old one
and then the equip event of the new one. For the player, the "magic select" interface sound plays.
Example: equipping a lesser power while a shout is equipped removes the shout from the slot.

A shout starts when the shout key is pressed. A power is cast when the key is released:

- It is cast at once. There is no charge time and no wait for an animation, and how long the key was
  held does not matter.
- It can be cast while a hand casts. Only a shout is refused then. One power is refused too: an
  Invisibility on the caster while a hand casts shows `sMagicCastMultiCast`.
- A greater power already used today is refused with `sMagicCastPowerUsed`.

## Input

There is no new key. Casting uses the same two buttons as melee and archery, chosen by what the hand
holds, as a drawn bow takes the attack button from the swing:

- A spell in the right hand takes the attack button.
- A spell in the left hand takes the block button.
- A hand with no spell leaves its button to melee.

The graph is told a spell is out through hand type 9 (`spell`), the value `magicbehavior.hkx` reads
([combat graph names](../combat/graph-names.md)). `bWantCastLeft` and `bWantCastRight` are true
while that hand casts, and `IsInCastState` is 1 while either does.

## Casting cues

The events a cast raises in the behaviour graph are on the
[casting graph events](casting-graph.md) page.

A released fire-and-forget hand waits for its spell-fire event before the spell leaves:
`MRh_SpellFire_Event` for the right hand and `MLh_SpellFire_Event` for the left. The release clips
raise them. While it waits, the hand's `bWantCast` is false, so the graph plays the throw. The hand
each event names is read from its prefix (`MRh`, `MLh`). The third spelling, `Spellfire`, has no
hand; it releases the right hand when that hand holds a staff.

In the game the spell-fire event is also where the magicka cost of a fire-and-forget spell with no
charge time is checked and taken. A cast that cannot pay then fails with the not-enough-magicka
notice and the hand resets. A concentration spell enters its held state at the same event, not at
the press. `BeginCastLeft` and `BeginCastRight` only start the charge. NPCs use the same events.
There is no time-out and no fallback: when the release event never comes, the spell does not leave,
and a refused release action interrupts the cast.

The main effect, defined under hand art below, gives the hand its sounds. A spell, a scroll, and the
enchantment of a staff all go into the same place, "the spell of this hand", and every cue reads
that place. So a staff and a scroll sound and look as a spell does. A weapon whose enchantment does
not work all the time fills the place too.

| `SNDD` kind | Starts | Stops |
| --- | --- | --- |
| 0 Draw/Sheathe | When the draw ends, or when a spell, scroll, or staff comes into a hand that is out | At the sheathe. Nothing starts it there |
| 1 Charge | When the charge starts, not at the press. A concentration cast and a cast with a charge time of 0 get it too | When the cast breaks off. Nothing was found that stops it when the charge is full [likely] |
| 2 Ready | When the charge is full, for a fire-and-forget spell only | At the spell-fire event, or when the cast breaks off |
| 3 Release | At the spell-fire event, when the cast succeeds. Of a concentration cast, only the player gets it, together with the Cast Loop | It plays to its end, also when the cast breaks off |
| 4 Cast Loop | At the spell-fire event of a concentration cast | When the cast ends |
| 5 On Hit | When the effect is applied, at each struck actor | It plays once |

A kind that the main effect does not have gives no sound. Apart from the Release sound of a
concentration cast, an NPC gets the same sounds as the player.

The sounds of the staff as a weapon are separate. The game plays the record's draw sound on the
graph event `BeginWeaponDraw` and its sheathe sound on `BeginWeaponSheathe`, so a staff can have
both kinds. The staff draw clips that were checked do not carry `BeginWeaponDraw`, so whether its
own draw sound is heard at each draw is [unknown].

### Hand art and casting light

The hand art does not wait for a cast. It is there the whole time a hand
holds a spell, a scroll, or a staff and the actor's weapons are drawn, also while the actor stands
still. The art of a staff rests in another sequence, `mIdleStaff`
([effect graphs](../animation/effect-graphs.md)). In `fireball01handeffects.nif` that sequence
turns all particles off, so the fire shows only during the cast. Of the 93 staff records, about 72
have a main effect with hand art.

- When the draw ends, each hand that holds a spell turns its art on.
- When the sheathe ends, each hand turns its art off, and a cast in that hand stops.
- When the spell in a hand changes, the art follows the new spell while the weapons are drawn or
  being sheathed. Otherwise it goes.
- When a spell is taken out of a hand that is out, its art is turned off at once. The next update
  checks again, for art that was still loading.
- When the player's view changes between first and third person, the art moves to the magic node of
  the other body. The Draw/Sheathe sound does not start again.

The art and the light come from the spell's main effect. That is the effect with the highest cost,
as a whole number; on a tie the earlier effect wins. An effect with flag bit 24 is skipped. For a
concentration spell, an effect with no projectile is skipped too.

The art model loads in the background. When it is ready, it hangs under the hand's magic node:
`NPC L MagicNode [LMag]` for the left hand and `NPC R MagicNode [RMag]` for the right.
`NPC Head MagicNode [Hmag]` serves the voice. For the player in first person, the node is in the
first-person arms, with the same names. The casting light is the effect's casting light `LIGH`. It
is made only once the art has attached, and it hangs under the same node. Turning the art off
removes both. An actor below the High [process level](../ai/ai-process-levels.md) gets the art without
the light.

Example: Flames (`FireDamageConcAimed`) names the art `Fireball01HandEffects` and the light
`MagicLightFireInHand` (`000140EC`): radius 36, colour (0.976, 0.847, 0.600), fade 3.0, and
falloff 1.0. The light has the slow-flicker flag `0x40`, but both flicker amplitudes are 0, so it
holds steady.

The art's own graph follows the cast through the hand's events, and its sequences turn the
emitters on and off ([effect graphs](../animation/effect-graphs.md#hand-art-of-a-readied-spell)). In
`fireball01handeffects.nif`, `mIdle` loops for 0.667 s: the fire core and the ember cloud emit, the
charge fire is off, and `BrightGlowMesh` has alpha 0, so the glow is hidden. In `mReady` the glow's
alpha is 0.7. In `mCharge` it rises to 0.65 by 0.5 s and to 0.7 by 2 s. `HeatRefraction` keeps
scale 1.0 and refraction strength 0.1, and scrolls its V offset from 0 to −1.

A dual cast loads no other art: with the same spell in both hands, each hand has its own copy.
During the dual cast one hand's copy goes to `DualRightHandIdle`, with every emitter off, and the
other charges or concentrates.
The game sets no limit on casting lights. The three light-offset game settings in `Skyrim.esm`, with
the values 13, −28, and −60, are never read.

```mermaid
flowchart TD
    D[Draw ends] --> H{Hand holds a spell?}
    H -- no --> X[No art]
    H -- yes --> L[Load the main effect's art]
    L --> A[Art hangs under the hand's magic node]
    A --> G[Casting light hangs under the same node]
    S[Sheathe ends, or the hand is emptied] --> O[Art and light go]
```

## Script surface

`HasMagicEffect` and its keyword forms test whether an actor carries an effect a spell could apply,
active or not. All four count every effect of the spells acting on the actor, so a carried ability,
disease, or addiction counts even while its conditions keep it inactive. An effect that waits to
start, or that was dispelled in this frame, counts too. An effect whose `MGEF` conditions fail at
the cast is never added ([the full
table](../scripting/papyrus-spell-natives.md#hasmagiceffect-and-the-dispel-natives)).

A script's `Spell.Cast` takes no cost, and `DoCombatSpellApply` takes one only for a spell with no
charge time ([Papyrus spell natives](../scripting/papyrus-spell-natives.md)).

## Spell names

A spell's type, casting, and delivery are named with the magic menu's own words: the
`sMagicType*` settings (`sMagicTypeVoicePower` for a shout), `sMagicConstantEffect`,
`sMagicFireAndForget`, `sMagicConcentration`, the five `sMagicDelivery*` settings, and the five
`sMagicSchool*` settings for the school of the costliest effect.

The school carries the spell's level, such as "Novice Destruction". The level comes from the
costliest effect's minimum skill: Novice below 25, Apprentice below 50, Adept below 75, Expert below
100, and Master from 100. The names are the
`sNoviceDisplayName`, `sApprenticeDisplayName`, `sJourneymanDisplayName` ("Adept"),
`sExpertDisplayName`, and `sMasterDisplayName` settings.

## Skill and cost

A caster's skill $`S`$ in the spell's school lowers the cost before any perk acts. The player's
multiplier is $`1 - (S / 400)^{0.65}`$, about 0.5939 at skill 100. The two numbers are
`fMagicCasterPCSkillCostBase` (0.0025, so 1/400) and `fMagicPCSkillCostScale` (0.65).

An NPC has its own multiplier: $`0.5 \cdot (1 - (0.005 \cdot S)^{0.5})`$. The first 0.5 is
`fMagicCasterSkillCostMult` and multiplies the whole bracket. The power 0.5 is
`fMagicSkillCostScale`. The 0.005 is built into the program.

| Skill | NPC pays, of the base cost | Player pays |
| --- | --- | --- |
| 0 | 0.5 | 1 |
| 25 | 0.323 | 0.835 |
| 50 | 0.25 | 0.741 |
| 100 | 0.146 | 0.594 |

So an NPC pays half even with a skill of 0. The skill is cut to a whole number. A skill below 0
counts as 0, and a cost below 0 becomes 0. The skill is that of each effect's own school, and the
costs of the effects are then added. An effect whose school is not a skill keeps its full base
cost, also for an NPC.

Two more settings change the base cost before the skill term. `fMagicAreaBaseCostMult` (0 in
`Skyrim.esm`) adds cost per foot of area, with the area clamped between `fMagicAreaScaleMin` (2.5)
and `fMagicAreaScaleMax` (100): each effect's cost is multiplied by $`1 + m \cdot \mathrm{area}`$.
`fMagicRangeTargetCostMult` (1) multiplies the cost of an aimed or target spell.
