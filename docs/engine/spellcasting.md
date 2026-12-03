---
type: Subsystem
title: Spellcasting
description: The spellbook, where spells come from, reading a tome, readying a spell to a hand,
  the fire-and-forget and concentration casts, what refuses a cast, abilities and powers, cast
  input, saving, and the script surface.
tags: [engine, magic, casting, spells, papyrus, conditions]
---

# Spellcasting

The caster knows spells, readies one to a hand, and casts it. A cast hands its effects to the
[active effect runtime](magic.md). Spells aimed at something else are on the
[spell delivery](spell-delivery.md) page.

The rules come from reading the install and from UESP: Magic Overview
(<https://en.uesp.net/wiki/Skyrim:Magic_Overview>), Magicka
(<https://en.uesp.net/wiki/Skyrim:Magicka>), Powers (<https://en.uesp.net/wiki/Skyrim:Powers>),
Books (<https://en.uesp.net/wiki/Skyrim:Books>), and Mod File Format/BOOK
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/BOOK>).

## The spellbook

The spellbook is a world state component ([runtime state](runtime-state.md)). It holds one
actor's known spells, the books it has read, the spell in each hand, and the game day each greater
power was last used.

These four live in one component because of one rule: a readied hand must name a known spell.
Forgetting a spell that is in a hand clears the hand in the same write. A save whose load order no
longer has a readied spell drops the hand instead of restoring it pointing at nothing. The
component's initializer enforces both.

A known spell this load order cannot resolve stays known, so removing a plugin destroys no progress.

## Where spells come from

1. The two start spells. UESP: "You will always know the spells Flames and Healing by the time you
   start Unbound, regardless of your race." The `SPIT` "PC Start Spell" flag is not how this works:
   in the whole vanilla load order it is set on exactly one record, `PCHealRateCombat`. Vanilla
   grants Flames and Healing from the intro quest's script, which OpenSky does not run. So the two
   are named by editor ID and resolved through the load order. A load order with neither grants
   nothing.
2. An actor's own `SPLO` list, on its `NPC_` and its `RACE`. The `SPCT` count before the list is not
   read: counting the entries gives the same answer and cannot disagree with the file. A vanilla
   race's list is its racial ability and its greater power. `NordRace` has `RaceNord` and
   `PowerNordBattleCry`.
3. Reading a spell tome.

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
Healing.". The space and the full stop are OpenSky's.

## Readying a spell to a hand

Spells have their own equip path. The item path refuses anything the owner does not hold, because
equipping an item from nowhere is how a duplication bug hides. A spell is never held: it has no
stack, and it cannot be dropped, sold, or given. Widening the item path would remove that guard.

So the two share only what they collide over: hands. The spellbook runtime handles both directions.
Readying a spell unequips the weapon or shield in that hand, and equipping a weapon unequips the
spell in its hand.

The hands a spell takes come from its `ETYP`, walked through the [EQUP graph](../formats/shouts-equip-slots.md)
like a weapon's. One distinction matters here: `BothHands` and `EitherHand` name the same two parents
and differ only in the `DATA` "use all parents" byte.

| Reading | Meaning | What readying does |
| --- | --- | --- |
| Fixed hands | Every hand it names, at once | Fills all of them |
| Choice of hands | One of them, the equipper picks | Fills the asked hand, or refuses if the slot does not offer it |
| No hand | A slot that takes no hand, such as Voice or Potion | Refused as not hand-equippable |

In the install, over 300 spells resolve to a hand. A few do not: `WerewolfChangeFX`,
`DLC1VampireChangeFX`, and the `DLC2VoiceElementalFury` set are typed as spells but use Voice or
nothing, because a script or a shout applies them. Most powers resolve to no hand. A power belongs on
the shout button, and the voice slot is not modeled yet, so a greater power cannot be readied
anywhere yet.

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
shout does ([casting cues](#casting-cues)). UESP states both shapes:

> Some spells will trigger immediately upon being cast and can be maintained as long as held.
> Others require holding to charge the spell and releasing to cast it. Casting a spell of either
> form depletes the caster's magicka based on the cost of the spell and will continue to do so if
> the spell is maintained. Attempting to cast a spell with a cost higher than your available magicka
> will result in the failure of the attempted casting.

Fire and forget:

1. Begin resolves the readied spell, checks every refusal, and starts charging. A spell with no
   charge time is ready at once.
2. The charge builds up to the charge time.
3. Release checks the cost against magicka, takes it, and applies the effects.

Releasing before the charge is full casts nothing and costs nothing. Magicka is checked at begin and
again at release, because it can fall in between: something can hit the caster during a half-second
charge. The cost is the one the [spell records](../formats/magic-records.md) already computed, so a
manual cost is respected.

Concentration: begin starts the held cast. The cost is taken continuously (`cost x delta`), so the
bar moves smoothly. The effects apply once at the start and once per whole second after that, so a
held heal starts healing when it starts costing. UESP: "Concentration spells do not have a set
duration. Rather, the duration is determined by how long you hold the casting trigger." The `SPIT`
cast duration is a minimum: a release inside it keeps the cast going until it ends. When magicka runs
out, the cast ends with the insufficient magicka refusal and takes what was left. The same
one-millisecond slack as for effects keeps a held spell from skipping an application each second.

## Dual casting

UESP "Skyrim:Magic Overview" (<https://en.uesp.net/wiki/Skyrim:Magic_Overview>): "once a
dual-casting perk has been taken, relevant spells can be 'overcharged' by casting with both the
right and left hands at the same time, resulting in a single, more powerful effect. The formula
seems to be: 2.2x spell effectiveness for 2.8x spell cost".

- The same spell must be readied in both hands, and the second hand must begin within 0.05 s of the
  first ([casting graph](casting-graph.md#a-dual-cast)). OpenSky starts the first hand at
  once and joins the second to it, instead of holding the first press back.
- A perk must pass `Can Dual Cast Spell` for the spell. Each vanilla school perk, such as
  `DestructionDualCasting`, sets it to 1 when `EPMagic_SpellHasSkill` names its school. Without
  such a perk, the two hands stay two casts.
- The first hand leads. The second only holds the spell, so the cast pays and applies once. Letting
  go of either hand releases it.
- The cost is `fMagicDualCastingCostMult` (2.8 in `Skyrim.esm`) times one cast, plus a base of 0.
  The charge time is `fMagicDualCastingTimeMult` (1) times one charge, plus a base of 0.
- Each entry's magnitude is multiplied by `fMagicDualCastingEffectivenessBase` (2.2) when its MGEF
  has Power Affects Magnitude, and its duration when it has Power Affects Duration. A spell with
  the `SPIT` flag No Dual Cast Modifications keeps its entries as authored.
- The skill use is that of one cast: "Dual-casting a spell gives the same experience per cast as
  one-handed cast."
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

The values are read from the install with `openskycli gmst list fMagicDualCasting`.

## Staffs

A staff casts its enchantment like a spell. UESP [Staves](https://en.uesp.net/wiki/Skyrim:Staves):
"using a staff does not use any of the caster's own Magicka; instead, it depletes the staff's
charge". So a staff cast:

- casts the staff's `ENCH` as a spell, with the enchantment's casting type, delivery, charge time,
  and cost. As for a spell, the charge time is the largest MGEF casting time of its effects, and
  only a manual-cost enchantment uses its `ENIT` charge time. Any other kind of enchantment has a
  charge time of 0. For example `StaffEnchParalyze` is fire-and-forget, aimed, 0.5 s to charge, cost
  300.
- pays from the staff's charge, not magicka. A staff with too little charge fails with
  `sMagicCastInsufficientItemCharge`, as an enchanted weapon does. An unmetered staff never runs dry.
- costs less with a higher skill in the enchantment's school. UESP says a higher skill lowers the
  charge cost, to about 1.7 times the uses at 100; that is the spell skill multiplier below. Each
  effect's base cost is lowered by the caster's skill in that effect's school, and the costs are
  added. A manual-cost enchantment costs its authored cost, which skill does not change. Then the
  caster's `Mod Spell Cost` perk entry point applies, as for any magic item that has a caster,
  when the perk's own conditions pass. The rule is the same for an NPC and the player.
- gives no skill experience, and cannot be dual cast.

OpenSky equips every one-handed weapon in the right hand, so only the right hand holds a staff. The
attack button casts with it instead of swinging. `openskycli game state player` shows the held staff
under `staff`: the item, its enchantment, its charge, and its capacity.

## What refuses a cast

Nothing fails silently.

| Refusal | Why |
| --- | --- |
| `noSpellReadied` | That hand holds no spell |
| `unknownSpell` | A readied spell this load order no longer has |
| `notCharged` | Released before the charge time |
| `insufficientMagicka` | At begin, at release, and during a held cast |
| `deliveryUnsupported` | A delivery OpenSky does not carry out ([spell delivery](spell-delivery.md)) |
| `abilityNotCastable` | An ability is carried, not cast |
| `powerAlreadyUsedToday` | The once-per-day rule |
| `castingAnother` | A self Invisibility spell while the other hand casts |

A player refusal also shows a HUD notice from a string setting: `sMagicCastInsufficientMagicka`
or `sMagicCastPowerUsed`. While a shout runs, a new press of a hand with a readied spell is
refused with `sMagicCastCastWhileShouting`. A shout begun during a cast shows
`sMagicCastShoutWhileCasting`. A self Invisibility spell begun while the other hand casts is
refused with `sMagicCastMultiCast`, as observed in the game. A refusal without a notice shows
`sMagicCastOKText`, which is empty in the install, so nothing appears. The notice shows once per
press, not each frame of a held cast. `sMagicCastRangedUnderwater` is never shown: no refusal
of a ranged cast under water was observed.

UESP: "Magicka will not regenerate while you are casting a spell." So a casting player stops only
magicka; health and stamina keep going. An NPC follows `bRegenNPCMagickaDuringCast`, which is false
in `Skyrim.esm`, so it stops too ([regeneration](actor-value-store.md#regeneration)).

## Abilities and powers

An ability (`SPIT` type ability) is not cast. The actor has it. Vanilla gives most ability entries
zero duration, meaning "as long as the actor has it". So every entry of an ability is stored as a
constant effect, whatever its duration, with the source kind `ability`. Once a second the effects
are reconciled with the abilities each loaded actor knows: a new ability is applied, and a forgotten
one is dispelled. A racial resistance therefore holds while the race keeps it. An entry with
conditions, such as a night-only bonus, is suspended while they fail
([conditions](magic.md#conditions)).

A greater power works once per game day. The spellbook records the whole day number each power was
last used, and a second cast that day is refused. Lesser powers have no limit: "Unlike Greater
Powers, each Lesser Power can be used an unlimited number of times per day."

## Input

There is no new key. Casting uses the same two buttons as melee and archery, chosen by what the hand
holds, as a drawn bow takes the attack button from the swing:

- A spell in the right hand takes the attack button.
- A spell in the left hand takes the block button.
- A hand with no spell leaves its button to melee.

A held button becomes a begin edge and a release edge, so it does not restart the charge every frame.
Unequipping during a cast cancels the charge.

The graph is told a spell is out through hand type 9 (`spell`), the value `magicbehavior.hkx` reads
([combat graph names](combat-graph-names.md)). `bWantCastLeft` and `bWantCastRight` are true
while that hand casts, and `IsInCastState` is 1 while either does.

## Casting cues

The events a cast raises in the behaviour graph are on the
[casting graph events](casting-graph.md) page.

A released fire-and-forget hand waits for its spell-fire event before the spell leaves:
`MRh_SpellFire_Event` for the right hand and `MLh_SpellFire_Event` for the left. The release clips
raise them. While it waits, the hand's `bWantCast` is false, so the graph plays the throw. A graph
that raises nothing lets the spell go after 0.4 seconds, an OpenSky value. The hand each event names
is read from its prefix (`MRh`, `MLh`). The third spelling, `Spellfire`, has no hand; it releases the
right hand when that hand holds a staff. [WARNING] Whether a staff's graph raises it is not
confirmed; without it, the 0.4-second fallback releases the staff.

In the game the spell-fire event is also where the magicka cost is checked. A cast that cannot pay
then fails with the not-enough-magicka notice and the hand resets. A concentration spell enters its
held state at the same event, not at the press. `BeginCastLeft` and `BeginCastRight` only start the
charge. NPCs use the same events.

OpenSky holds the player's concentration hand in its ready phase, with no Ready sound, until the
event. The event checks the cost and starts the spell, or resets the hand with the notice. A graph
that raises nothing starts it after the same 0.4 seconds. A release before the event still casts
the spell for its minimum time. NPC hands raise no events into the caster, so an NPC's
concentration spell starts when its charge ends.

The spell's main effect, defined under hand art below, gives the hand its sounds. CK wiki "Magic
Effect":

| `SNDD` kind | Plays |
| --- | --- |
| 0 Draw/Sheathe | "when the player draws or sheathes their weapons with this spell in either hand" |
| 1 Charge | for a fire-and-forget spell, from the press until the charge is full |
| 2 Ready | for a fire-and-forget spell, while it "reaches its 'Ready' state" until the release |
| 3 Release | "when the player releases the button and successfully casts the spell" |
| 4 Cast Loop | for a concentration spell, "loops while the button is pressed" |
| 5 On Hit | "when this effect is applied to its target", at each struck actor |

A looping descriptor plays until the step ends; a one-shot plays once. NPC casters get the same
cues.

### Hand art and casting light

Read from the game program. The hand art does not wait for a cast. It shows the whole time a hand
holds a spell and the actor's weapons are drawn, also while the actor stands still.

- When the draw ends, each hand that holds a spell turns its art on.
- When the sheathe ends, each hand turns its art off, and a cast in that hand stops.
- When the spell in a hand changes, the art follows the new spell while the weapons are drawn or
  being sheathed. Otherwise it goes.
- When a hand becomes empty, its art goes at the next update.

The art and the light come from the spell's main effect. That is the effect with the highest cost,
as a whole number; on a tie the earlier effect wins. An effect with flag bit 24 is skipped. For a
concentration spell, an effect with no projectile is skipped too.

The art model loads in the background. When it is ready, it hangs under the hand's magic node:
`NPC L MagicNode [LMag]` for the left hand and `NPC R MagicNode [RMag]` for the right.
`NPC Head MagicNode [Hmag]` serves the voice. For the player in first person, the node is in the
first-person arms, with the same names. The casting light is the effect's casting light `LIGH`. It
is made only once the art has attached, and it hangs under the same node. Turning the art off
removes both.

Example: Flames (`FireDamageConcAimed`) names the art `Fireball01HandEffects` and the light
`MagicLightFireInHand` (`000140EC`): radius 36, colour (0.976, 0.847, 0.600), fade 3.0, and
falloff 1.0. The light has the slow-flicker flag `0x40`, but both flicker amplitudes are 0, so it
holds steady.

The art's own graph follows the cast through the hand's events, and its sequences turn the
emitters on and off ([effect graphs](effect-graphs.md#hand-art-of-a-readied-spell)). In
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

In OpenSky the player's hands follow these rules. An NPC's hand shows its art while it casts,
because NPC hands are only readied for a cast. The art and the light sit on the magic node of
the actor's posed skeleton: for the player in first person, the arms' skeleton. An actor with
no posed skeleton gets the light in front of its eye.

## Saving

The spellbook goes in the `SPLB` chunk ([save chunks](../formats/opensky-save.md#chunks)). Readied
hands are saved, and casts are not. A readied spell is a choice the player made. A charge in
progress is frame state, and restoring it would put the player back mid-cast with magicka already
spent. Nothing rejects a spellbook on content. Duplicates, a hand naming an unknown spell, and a
used-power entry for a forgotten spell are all cleaned up by the component's initializer.

## Script surface

Eight condition functions read a magic snapshot per actor ([conditions](../formats/conditions.md)).

`HasMagicEffect` and its keyword forms test whether an actor carries an effect a spell could apply,
active or not. All four count every effect of the spells acting on the actor, so a carried ability,
disease, or addiction counts even while its conditions keep it inactive.

Twelve Papyrus natives reach the spellbook and casting, `RemoteCast` among them
([spell natives](papyrus-spell-natives.md)).

## Spell names

A spell's type, casting, and delivery are named with the magic menu's own words: the
`sMagicType*` settings (`sMagicTypeVoicePower` for a shout), `sMagicConstantEffect`,
`sMagicFireAndForget`, `sMagicConcentration`, the five `sMagicDelivery*` settings, and the five
`sMagicSchool*` settings for the school of the costliest effect. Without a
string table, the record's own enum names stay.

The school carries the spell's level, such as "Novice Destruction". The level comes from the
costliest effect's minimum skill: Novice below 25, Apprentice below 50, Adept below 75, Expert below
100, and Master from 100, as UESP's "Skyrim:Magic" page lists the five levels. The names are the
`sNoviceDisplayName`, `sApprenticeDisplayName`, `sJourneymanDisplayName` ("Adept"),
`sExpertDisplayName`, and `sMasterDisplayName` settings.

## Skill and cost

A caster's skill in the spell's school lowers the cost before any perk acts. UESP's
"Skyrim:Magic Overview" (Spell Cost) gives the player's multiplier as `1 − (skill / 400)^0.65`,
about 0.5939 at skill 100. The two numbers are `fMagicCasterPCSkillCostBase` (0.0025, so 1/400)
and `fMagicPCSkillCostScale` (0.65).

For an NPC, OpenSky uses the same shape with the NPC settings: `1 − fMagicCasterSkillCostMult ×
(skill × fMagicCasterSkillCostBase)^fMagicSkillCostScale`. `Skyrim.esm` has no
`fMagicCasterSkillCostBase` record, so the Creation Kit default 0.005 applies. No source states the
NPC formula; this is OpenSky's reading of the setting names.

Two more settings change the base cost before the skill term. `fMagicAreaBaseCostMult` (0 in
`Skyrim.esm`) adds cost per foot of area, with the area clamped between `fMagicAreaScaleMin` (2.5)
and `fMagicAreaScaleMax` (100): each effect's cost is multiplied by `1 + mult × area`.
`fMagicRangeTargetCostMult` (1) multiplies the cost of an aimed or target spell. No source gives
either form; it is OpenSky's reading of the names. At the vanilla values neither changes a cost, so
a stored cost stays as it is. A manual cost is never changed.
