---
type: Subsystem
title: Interaction targeting
description: How the use key picks a target along the view ray, what each record type offers,
  who hears an activation, how items are taken and dropped, and how the HUD shows the target.
tags: [engine, interaction, collision, streaming]
---

# Interaction targeting

The use key (F) has one path shared by doors, containers, activators, items, and actors. The
current target under the crosshair is a value. Pressing F sends one typed event. The HUD, sound,
scripts, and doors all listen to that event. None of them picks targets on its own.

## What can be used

When the cell builder builds a cell, it records for each usable reference: the `REFR` and base
FormIDs, the position, a name (base `FULL`, then `EDID`, then the FormID), and an action.
The game's prompt shows the reference's display name: a quest alias name or a custom name when
there is one, else the base `FULL` ([display names](journal.md#display-names)). A tempered item
adds its quality word.

| Base | Action |
| --- | --- |
| `DOOR` | Open |
| `CONT` | Search. The use key opens the container menu on it |
| `ACTI` | Activate. `RNAM` replaces the word |
| `TREE` | Harvest |
| `FLOR` | Harvest. `RNAM` replaces the word |
| `TACT` | Talk |
| `FURN` | Activate. A bench with `WBDT` also opens a [crafting](crafting.md) session |
| `MISC`, `WEAP`, `AMMO`, `ALCH`, `INGR`, `BOOK`, `KEYM`, `SLGM`, `APPA` | Take |

An actor is not in this table: a living one is Talk, a dead one Search, which opens the container
menu on its inventory ([ragdoll](ragdoll.md#looting-a-corpse)). How the cast finds an actor is under
[actors](#actors).

`FULL` and `RNAM` are lstrings, so a localized plugin reads them from its string table. The
action words are English for now. Localized words from game settings come later.

`ARMO` is not takeable yet, although it can be carried. Its world model is `MOD2` or `MOD3`, and
its worn pieces come through `ARMA`, not one `MODL`. That needs the equipment work.

Not usable: `MSTT`, an `ACTI` with "ignore object interaction", an automatic `DOOR`, and a `FURN`
whose marker flags turn off activation. The fields are on the
[world records](../formats/world-records.md) page.

## Picking a target

### In the game

The game finds the target with one sphere cast along the camera's view direction. The sphere has
a radius of 16 units. The cast starts at the first-person eye point. In third person, the game
adds only the sideways and the upward part of the over-the-shoulder camera offset, not the zoom
distance, so zooming out does not shorten the reach. The cast skips the player's own body.

| Reach | Cast length | Activate limit |
| --- | --- | --- |
| Normal | 180 | 180 |
| A telekinesis effect is active | the larger of 180 and the telekinesis range | 180 |
| Commanding a follower | 800 | 800 |
| The target's race is "extra large" (dragons, giants, mammoths) | as above | 500 |

All values are in game units, and game settings control the 16, 180, and 500. The telekinesis
range is 15 feet, at 22 units per foot, so 330 units; perks change it. A loose physics object
past the activate limit but inside that range becomes the telekinesis target only, and the
activate target is then none. Distance runs from the start point to the hit point.

Only physics collision can be hit, so an object without collision is never picked. The cast has
its own collision layer. The collision layer records in `Skyrim.esm` say which layers it meets:

| Meets | Does not meet |
| --- | --- |
| static, animated static (door leaves), clutter, weapon, props, trees, terrain, ground, trigger, trap, debris, transparent, invisible wall, water, biped, dead ragdoll, character controller, projectile, spell | non-collidable, portal, acoustic space, critter, ward, biped without controller, avoid box, camera sphere, door detection |

```mermaid
flowchart TD
    A[Sphere cast: every hit, sorted by distance] --> B[Exact test on up to 10 hit objects of each kind]
    B --> C{Kind of body}
    C -- clutter, weapon, some statics --> D[Ray against its collision shape]
    C -- anything else --> E[Ray against its drawn 3D]
    D --> F[Nearest exact hit]
    E --> F
    F --> G{Valid target?}
    A --> H["Fuzzy test: hits not on static, terrain, ground, or portal layers"]
    H --> I[Smallest side distance to the centre line, with a clear line of sight]
    G -- no --> J[Fuzzy winner, if valid]
    G -- yes --> K{Fuzzy winner differs?}
    I --> K
    I --> J
    K -- same object --> L[Keep it, with the shorter distance]
    K -- fuzzy is a carryable item, exact is not --> M[Fuzzy winner]
    K -- otherwise --> N[Exact hit]
```

A hit body maps to its scene node, and the game walks up the node parents to the placed reference
that owns them. So a hit on a moving door leaf targets the door. A hit is skipped when any node on
that path is hidden, or when a perk's "Filter Activation" entry point refuses the object.

The fuzzy test is on by default; a game setting turns it off. Its line-of-sight check runs for at
most 5 candidates. It is how a door behind a wall's edge can still be targeted: the wall is the
nearest exact hit, it is not valid, and the door wins through the fuzzy test when the line to its
contact point is clear. Carryable items are weapons, armour, books, notes, scrolls, ingredients,
potions, misc items, apparatus, ammunition, keys, soul gems, and lights marked carryable.

Refused targets: an object with an empty display name, any static or static collection, and a
light that cannot be carried. A moveable static is not refused here. Disabled and deleted
references have no collision, so the cast cannot reach them. Dead actors are valid targets.

#### Actors

- The sphere cast meets an actor in two ways: its character controller body (layer
  `L_CHARCONTROLLER`), or one of its ragdoll hit bodies (layer `L_BIPED`).
- The exact test for an actor is a ray against its drawn model, not against a collision shape. The
  pick walks the node tree and skips hidden nodes. Whether a skinned body is tested per triangle or
  only by its bounds is not confirmed.
- An actor hit that fails the exact test can still win the fuzzy test: one of its collision bodies
  lies within 16 units of the centre line, and the line of sight is clear.
- So a horse can be picked anywhere on its body: head, rump, or legs. `HorseRace` lacks race flag
  `0x40000`, so its hit bodies are on `L_BIPED`, which the cast meets.
- A race with flag `0x40000` puts its hit bodies on `L_BIPED_NO_CC`, which the cast does not meet.
  Only its controller body can be picked. These are the dragons, the wisps, the ice wraiths, the
  swarms, and the magic anomaly ([race data](../formats/race-data.md)).
- The reach is the same as for any object: 180 units, or 500 for an "extra large" target race.

The target is picked again in each player update, every frame, not only after the view moves.
The "Filter Activation" test runs on each hit the pick considers. While a pausing menu is open
the update is skipped, and the old target and prompt stay. The HUD hears only when the target or
the telekinesis target changes.

While the activate control is disabled, as by a script during the opening cart ride, the pick does
not run. Each update clears it: no activate target, no telekinesis target, no position. The same
happens when the camera is not in first or third person. So no prompt shows while activation is
off.

### In OpenSky

The game view gives a view ray in first and third person. In fly mode, and while the activate
control is disabled, it gives none: no pick runs, the target is cleared, and no prompt shows.
The ray is normalized, finite, 192 units long, and runs along the view direction. It starts at the
eye in first person. In third person it starts at the orbit pivot, the eye height above the feet,
moved sideways by the shoulder offset, not at the camera 167 units behind: from there a door
80 units ahead was out of reach. Grabbing a loose object aims along the same ray.

- [WARNING] OpenSky casts a thin ray, not a 16-unit sphere, its reach is 192 units, not 180, and
  it has no fuzzy test, no follower or telekinesis reach, and no "extra large" race limit.
- [WARNING] OpenSky picks an actor by its capsules, not by its hit bodies and drawn model. A long
  body, such as a horse's, adds the capsule along its length and the two end balls from its
  skeleton's `BBX` bound ([character shapes](character-shapes.md)). So a horse can be picked along
  its flank, also from the third-person ray beside the player. Its raised head and its legs lie
  outside these shapes and cannot be picked.

The broad phase searches the loaded static collision trees with the ray's bounds. The exact test
checks triangle meshes, convex faces, boxes, spheres, and capsules, after moving the ray into each
shape's local space. The ray keeps its original parameter through that move, so distances stay
right under rotation and uneven scale. Equal distances go to the lower `REFR` FormID.

The nearest collision hit is found first, and only then is its usable data looked up. So a wall
hides an activator behind it, also where the game's fuzzy test would find it.

Actors are not in the collision trees. A second test checks the view ray against actor capsules,
and an actor becomes a normal target with the action "Talk". Only an actor near the ray gets its
prompt worked out, such as `sRide`. The nearest solid hit still blocks it: an actor counts only if
it is nearer than any geometry on the ray ([dialogue menu](dialogue-menu.md)).

## Activation

A target change publishes the target, the exact hit point, and the distance. F publishes one event
for the current target.

The event goes to several listeners, in the order they registered:

1. World sound plays the activation sound.
2. The Papyrus bridge records the activation and queues `OnActivate`.
3. World items take the object, if it is takeable.

Each is a separate result of the same event. Scripts listen beside the engine's own behavior and
never replace it.

The event carries a FormID, which depends on the load order. The Papyrus listener turns it into a
session-stable `ReferenceKey` through the loaded cells. An event for a reference no loaded cell knows
is dropped, not recorded under a guessed identity. See [Papyrus
activation](papyrus-activation.md) and [runtime state](runtime-state.md).

Activating an actor also sends a talk event with the speaker's `ReferenceKey`, because dialogue and
saves name a speaker that way. It fires after the normal event. So sound and scripts see an actor
activation exactly like a door activation, before any menu opens. A `TACT` talking activator
sends the same talk event, with its own reference as the speaker and the base's `VNAM` voice
type ([world records](../formats/world-records.md)).

A door with the "Open" action asks for a transition for that exact reference. With an `XTEL` it
follows the [interior](interiors.md) path. Without one, it still sends the event, but has
no open animation yet.

A bed is a `FURN` whose model has a sleep marker (animation type 2). Its prompt reads "Sleep",
and using it opens the [rest menu](sleep-wait.md).

### Load doors

A door with `XTEL` names where it leads instead of its own `FULL`, as observed in the game:
the crosshair over Breezehome's front door reads "Open Breezehome". The name is the far
door's interior cell `FULL`, or for an exterior the `FULL` of the worldspace that holds it,
such as "Whiterun". A door whose destination has no name keeps its own name.

### Automatic doors

A `DOOR` with `FNAM` bit 0x02 ("Automatic") opens when the player walks into it, not with the
use key. The Creation Kit wiki page "Door" (<https://ck.uesp.net/wiki/Door>) says it is
activated when the player enters its space. OpenSky takes that space as the base's `OBND` box
at the reference's position, rotation, and scale. A door without bounds is left out. The door
fires once when the feet enter the box, and again only after they leave it. In `Skyrim.esm` the
automatic doors are the `AutoLoadDoor01` family, invisible load doors at the mouth of some caves.

Three game settings from the install tune them. No source says how the game applies them, so
each use is OpenSky's reading:

- `fAutoDoorActivateDistance`: the door opens only while the feet are inside its box and within
  this distance of the door's reference.
- `fAutoDoorDisplayDistance`: when the crosshair is on nothing else, the HUD names the nearest
  automatic door within this distance, as `sTo` ("To") and the destination, such as
  "To Skyrim". The crosshair never picks one directly.
- `fTeleportDoorActivateDelayTimer` (0.6 s): after the player uses a load door, the finished
  destination is shown only once this time has passed. A rebuild of the same interior does not
  wait.

The game starts the fade of an automatic door at once, over 0.5 s, and the player sets it off
by distance, at 350 units from the door. An NPC uses an automatic door at 250 units and fades
out within 150 units of it. An NPC that goes through any door fades out over 0.5 s. A door with
the `FNAM` "Minimal Use" flag (0x08) is left out of an NPC's path when another way exists. The
open sound of a normal load door starts as it is used and plays over the fade, so most of an
open animation is hidden by the black. Most automatic doors have no model and so no animation.

The game refuses a door to a rider with `sNotAllowedToUseAutoDoorsWhileonHorse`. OpenSky refuses
every door while the player sits on a mount, and posts that message ([riding](riding.md)).

### Activate parents

A reference with `XAPR` children passes its activation on to them
([Papyrus activation](papyrus-activation.md)). Each child has a delay in seconds
(Creation Kit wiki "Reference", <https://ck.uesp.net/wiki/Reference>). A child with a delay
above 0 activates once that many seconds of world time have passed, so a menu pause holds it.
A reference with `XAPD`
"Parent Activate Only" can be activated only by its parent or a script. The use key on it shows
`sRemoteActivation`, "This object is activated from somewhere else.", as the Creation Kit wiki
[settings list](https://ck.uesp.net/wiki/Category:Settings) describes. An automatic door with the
flag has no target.

## Refused activations

After the lock gate, `ActivationRefusalRule` refuses a press with a notice. The checks, in order:

| Case | Notice |
| --- | --- |
| Parent Activate Only | `sRemoteActivation` |
| Talking to an unconscious actor (`SetUnconscious`) | name + `sNoTalkUnConscious` |
| Talking to a calmed actor | `sActivateCreatureCalmed` for a creature, else name + `sActivateNPCCalmed` |
| Talking to an actor that flees | name + `sNoTalkFleeing` |
| Talking to an actor in a playing scene | `sSceneBlockingActorActivation` |
| Furniture whose every seat another actor sits in | `sObjectInUse` |
| Furniture whose every seat another actor walks to | `sFailedActivation` |
| A crafting station or bed while the player is in combat | `sCombatCannotActivate` |
| Furniture, when the player's race is a child race | `sNoChildUse` |

A creature is an actor without the `ActorTypeNPC` keyword. The order, and which targets refuse
use in combat, are OpenSky's reading of the settings' words.

## Locks

A door or container with `XLOC` lock data passes through the lock gate before any listener
hears the press. A carried key unlocks it and the press goes on. A pickable lock opens the
lockpicking menu instead; a "requires key" lock refuses. The prompt reads "Unlock" and the
name gains the difficulty, such as "Chest (Adept)". See [locks](locks.md).

## Taking and dropping

World items need no menu. Taking an object is a world change. Each is one world state write, so the
change log, the cell rebuild, and the save all see it with no extra work.

| Operation | Inventory | World |
| --- | --- | --- |
| Take | Add to the player | A plugin object is marked deleted. A spawned object is removed completely |
| Drop | Remove from the player | A new spawned object with a new generated key |
| Container transfer | Move both ways | Nothing. Only items move |

In each operation the inventory math runs first, and can fail. The world write happens only after
it succeeds. So a take that would overflow the player's stack leaves the item in the world. It does
not delete it into nowhere.

A reference stands for `XCNT` items, or its spawned count, or one. An `XCNT` of 0 or less counts as
one, because an object in the world is at least one item.

A spawned object is removed completely on take, not marked deleted. It exists only because the world
state says so. Dropping that state removes it, and leaves nothing behind to fill every later save.

## Containers

A container session is a live view of one container, not a copy. Its contents are read again on
every access, so a script that empties the chest during the session shows up at once. Each transfer
moves all or nothing. "Take all" is not all-or-nothing across stacks. A later stack can only fail
by overflowing a player stack of over two billion, and stopping there is better than refusing to
empty the chest.

The session sets the container's "open" state when it starts and clears it when it ends. The Papyrus
bridge toggles "open" for doors, because one activation is one swing. A container is open for as
long as its session lasts, and only the session knows that.

## Harvesting

Activating a `FLOR` or `TREE` reference adds its `PFIG` produce to the player inventory and sets
a harvested component on the reference. A produce that names an `LVLI` gives the list's
deterministic pick, as container baselines do. A harvested reference shows `Harvested` in place
of the action word, and activating it does nothing. The component is saved in the `HRVS` and
`HRVD` chunks ([OpenSky save](../formats/opensky-save.md)).

Each harvest rolls the plant's `PFPC` chance for the season of the game date. The CK wiki says
the produce is given "depending upon the harvest chance set for that season"
([Flora](https://ck.uesp.net/wiki/Flora)). A failed roll gives nothing, and the plant still reads
as harvested. The seasons follow the Tamriel months in
[UESP Lore:Calendar](https://en.uesp.net/wiki/Lore:Calendar): spring is First Seed to Second
Seed, summer is Midyear to Last Seed, fall is Hearthfire to Sun's Dusk, and winter is Evening Star
to Sun's Dawn. Six vanilla plants, such as `ChickenNest`, have 0 in every season. They still give
produce in the game, so a plant with no chance in any season always yields. Without a game clock
the roll is skipped. Mod Ingredients Harvested ([perk entry points](perk-entry-points.md))
sets how many times a yield is granted.

## Grow back

A harvested plant grows back when its cell resets ([cell reset](cell-reset.md)): the
player leaves the cell, stays away for `iHoursToRespawnCell` game hours, and comes back. The
install has 240 hours, which is 10 game days.

## Where a drop lands

A dropped object lands one step in front of the camera and one standing height below it. These are
fixed offsets, not physics. The forward direction is flattened to the ground first, so looking at the
sky does not throw the item behind the player. A camera looking straight up or down puts the item
right below the eye. The object belongs to the interior if one is open, or else to the exterior cell
at the grid center.

How a spawned object is named, built, and saved is on the [runtime state](runtime-state.md)
page.

## HUD

### In the game

The prompt text is not rebuilt every frame. A "crosshair changed" mark is set by: a new activate
or telekinesis target, the follower "Wait Here" display turning on or off, a door unlocked, an
actor dying (with a kill move or not), an object grabbed or released or let go by telekinesis,
the dialogue view closing, a HUD reset, and a few other player state changes. The next update
rebuilds the text and clears the mark:

```mermaid
flowchart TD
    A{Activation disabled?} -- yes --> B[Empty prompt]
    A -- no --> C{Filter Activation refuses the target?}
    C -- yes --> B
    C -- no --> D[Target's action word, such as Ride]
    D --> E{Set Activate Label gives text?}
    E -- yes --> F[That text replaces the word]
    E -- no --> G[Keep the word]
    F --> H{Telekinesis target only?}
    G --> H
    H -- yes --> I[The name alone]
    H -- no --> J[Word and name]
```

While activation is disabled the mark is set in every update, so the empty prompt is sent every
frame. "Activate" perk entries do not change the prompt. They are worked out only when the player
presses activate, to build the "What would you like to do?" choice. Adding a perk, or a perk
condition changing, does not rebuild the prompt while the target stays the same. Only "Filter
Activation", which runs in the pick, can: when it starts or stops refusing the object, the pick
result changes.

### In OpenSky

The vanilla `hudmenu.swf` bridge listens for target changes. It only stores the new target. The
renderer applies the prompt, compass marker, and heading together between frames. The prompt is
built when the target changes, and each frame of follower command mode. "Activate" perk entries
do not change it; "Set Activate Label" does.

The prompt is the action word and the name, for example `Open <door name>`. The action word is a
string setting, chosen at run time:

| Target | Setting |
| --- | --- |
| An item or a container that is not the player's to take | `sSteal`, `sStealFrom` |
| A book | `sRead` |
| An actor while the player sneaks | `sPickpocket` |
| A bed, a seat, other furniture | `sFurnitureSleep`, `sSit`, `sUse` |
| A bed someone else owns | `sFurnitureSleep`, and `(<sOwned>)` after the name |
| A door or other openable that is open | `sClose` |
| Anything else | `sTake`, `sSearch`, `sOpen`, `sHarvest`, `sTalk`, `sActivate` |

The steal texts carry their own red `<font>` markup, which the HUD movie's crosshair text field
shows. An `ACTI` with its own `RNAM` verb keeps it. Lock and harvest labels apply on top.

The compass marker is at the reference's position, not the hit point, so it stays steady while
the ray moves over the object. No target hides the prompt and removes the marker. The HUD only
listens. It is not a second interaction system.
