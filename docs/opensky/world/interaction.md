---
type: Subsystem
title: Interaction targeting
description: How OpenSky picks a use-key target, sends the activation event, takes and drops items, and shows
  the target on the HUD.
tags: [engine, interaction, collision, streaming]
---

# Interaction targeting

The game's rules are on [the Skyrim page](../../skyrim/world/interaction.md).

The use key (F) has one path shared by doors, containers, activators, items, and actors. The
current target under the crosshair is a value. Pressing F sends one typed event. The HUD, sound,
scripts, and doors all listen to that event. None of them picks targets on its own.

## What can be used

When the cell builder builds a cell, it records for each usable reference: the `REFR` and base
FormIDs, the position, a name (base `FULL`, then `EDID`, then the FormID), and an action.

`FULL` and `RNAM` are lstrings, so a localized plugin reads them from its string table. The
action words come from string settings ([HUD](#hud)).

## Picking a target

### In OpenSky

The game view gives a view ray in first and third person. In fly mode, and while the activate
control is disabled, it gives none: no pick runs, the target is cleared, and no prompt shows.
The ray is normalized, finite, 180 units long, and runs along the view direction. It starts at the
eye in first person. In third person it starts at the orbit pivot, the eye height above the feet,
moved sideways by the shoulder offset, not at the camera 167 units behind: from there a door
80 units ahead was out of reach. Grabbing a loose object aims along the same ray.

The ray carries two lengths: how far the cast goes, and how far a target may be. Follower command
mode raises both to `fFavorRequestPickDistance`. While the player holds a Telekinesis effect, only
the cast gets longer.

`ActivationPick` holds the rules, without any state. The streamer gives it two hits:

- The exact hit is the nearest thing on the thin ray. The game's rule picks the
  [collision shape or the drawn model](../../skyrim/world/activation-pick.md#which-shape-the-exact-test-meets)
  of each object.
- The fuzzy hit comes from a 16-unit sphere that moves along the ray. Each shape gives the point
  where the sphere first touches it. The touch nearest to the ray wins, if a sight ray to it is
  free.

Only then is each hit turned into a usable target. A wall is not usable, so a door beside the ray
wins in front of it. The limit is checked last, and only for the winner.

Each placed collision shape keeps the Havok layer of its body. The fuzzy test leaves out the static,
terrain, ground, and portal layers.

`StaticCollisionShape.isPicked(layer:)` holds the layers that the pick meets. Shapes that block no
one, such as the clickable boxes on layer 15, are not in the collision of the world. Each cell keeps
them apart in `pickVolumes`, which only the pick reads.

`StaticCollisionShape.holds(_:)` tells whether the camera point lies inside a shape. Only the pick
asks it, and it follows the game's rule for
[a shape around the start point](../../skyrim/world/activation-pick.md#a-shape-around-the-start-point).

`ActivationGateSeam.isFiltered` answers the "Filter Activation" perks. The pick asks it once for
each reference it hits, and leaves a refused one out of both tests. The land quads under the ray
take part in the exact test and in the sight ray of the fuzzy test, so nothing behind a hill is
picked. The land has no reference, so it is never a target.

The collision reader keeps whether a body's outermost shape is a MOPP tree, in
`StaticCollisionShape.isMeshTree`. A cell keeps the drawn models of its references in
`drawnReferences`. `Renderer.drawnMove(of:)` tells how far physics, a script, or a vehicle moved a
reference from there. Nodes that an animation moves, such as a door leaf, are read at their present
pose. A mesh whose bounding sphere the ray misses is left out before its triangles are read. A
reference that no loaded cell built has no known model, so its collision shape is tested.

The broad phase searches the loaded static collision trees with the ray's bounds. The ray test
checks triangle meshes, convex faces, boxes, spheres, and capsules, after moving the ray into each
shape's local space. The ray keeps its original parameter through that move, so distances stay
right under rotation and uneven scale. Equal distances go to the lower `REFR` FormID.

Actors are not in the collision trees. Each actor near the ray brings its own shapes: the upright
capsule, the capsules of a long body from its skeleton's `BBX` bound
([character shapes](../physics/character-shapes.md)), and its hit bodies at the drawn pose. So a
horse can be picked at its head and legs. The moving sphere and the sight ray use these shapes. A
ragdoll gives its own bodies.

The thin ray tests the [drawn model](../../skyrim/world/activation-pick.md#the-test-against-the-drawn-model)
of each actor that the moving sphere met. `ActorAnimationPlayback.pickShapes` gives it: the posed
bone sphere of a skinned mesh, and the triangles of a mesh fixed to one bone, such as a sword.
Hidden nodes are left out when the model is built. An actor without a playback is tested by its
bodies. Only an actor near the ray gets its
prompt worked out, such as `sRide`. A picked actor becomes a normal target with the action "Talk"
([dialogue menu](../ui/dialogue-menu.md)).

Every actor the ray can reach takes part, also a hostile one. Only the player's own mount is left
out. An actor the player can do nothing with is still the target, so it hides what is behind it. It
shows no words and no marker, and the use key does nothing. In follower command mode it shows
"Attack". An actor whose furniture disables activation is no target, but the exact ray ends at it.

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
session-stable `ReferenceKey` through the loaded cells. An event for a reference no loaded cell
knows is dropped, not recorded under a guessed identity. See [Papyrus
activation](../scripting/papyrus-activation.md) and [runtime state](../saves/runtime-state.md).

Activating an actor also sends a talk event with the speaker's `ReferenceKey`, because dialogue and
saves name a speaker that way. It fires after the normal event. So sound and scripts see an actor
activation exactly like a door activation, before any menu opens. A `TACT` talking activator
sends the same talk event, with its own reference as the speaker and the base's `VNAM` voice
type ([world records](world-records.md)).

A door with the "Open" action asks for a transition for that exact reference. With an `XTEL` it
follows the [interior](interiors.md) path. Without one, it opens and closes in place
([object animation](../animation/object-animation.md)).

### Doors

How load doors are named, how they fade before the move, and how automatic doors open is on the
[doors](../../skyrim/world/doors.md) page. The [region rules](../../skyrim/formats/weather.md#regn)
give the place name.

`CellSceneBuilder` names a load door when it builds the cell, through `LoadDoorName`. For an
exterior it uses the regions at the arrival door, because it does not know which cells are loaded.
It also stores the arrival cell in `PlacedInteraction.arrival`. When the streamer reads the
door and that cell is loaded, it shows the loaded cell's `CellScene.placeName` instead. The use
prompt and the "To" line of an automatic door read the same name.

## Refused activations

The gate asks its checks in the order of `ActivationGateStep`. The script bridge answers
`activation`: a destroyed or nameless target, "Parent Activate Only", and a blocked activation.
After it come `lock` and `ownUse`, where `ActivationRefusalRule` runs the actor and furniture tables
of [the Skyrim page](../../skyrim/world/interaction.md#refused-activations). `RestRule` checks the
places of a bed.

`ActivationRefusal.sendsActivate` tells whether the press got as far as the `OnActivate` event. The
scripts then hear it from the refusal, because no `InteractionEvent` follows a refused press. A
carried key answers `unlocked`: the scripts hear that press, and `CellStreamer.Activation` starts it
again as a normal one.

`ActivationGateSeam.onFailedPress` fires only for the use key, with nil for a press without a
target. A script's `Activate` does not fire it. `ActivationRefusalRule.playsFailedSound` then
decides between the sound and silence, and `playInterfaceSound` plays it with no place in the
world.

A body counts as fading while the script bridge or a dismissed summon fades it in the render poses.
The bridge remembers the End script of each spoken line until it has returned
(`isLineEndRunning`). Both also refuse the search of a dead body. The water test runs last, before the
dialogue menu opens, so a mount and a pickpocket never reach it.

An actor that cannot talk has no prompt (`hidesPrompt`). A press on it sends the `InteractionEvent`
and no talk event, so scripts hear `OnActivate` and nothing opens. Mounting runs from the talk
event, so it comes after the gate.

## Locks

A door or container with `XLOC` lock data passes through the lock step of the gate, so
sound and the inventory hear only a press the lock let through.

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

Activating a harvestable reference sets a harvested component on the reference. A harvested
reference shows `Harvested` in place of the action word, and activating it does nothing. The
component is saved in the `HRVS` and `HRVD` chunks ([OpenSky save](../formats/save.md)). Without a
game clock the roll is skipped.

Harvesting an owned plant reports a [theft](../../skyrim/crime/bounty.md#what-is-a-theft) with the
same witness test as a pick-up.

## Where a drop lands

A dropped object lands `fPlayerDropDistance` times the player's scale in front of the camera, and
one standing height below it. It is placed there, not thrown with physics. A wall that a sphere of
the item's 3D radius would meet stops it short. Drops in a row turn around the player in a fan, so
they do not pile up ([dropped items](../../skyrim/items/dropped-items.md)). The forward direction is
flattened to the ground first, so looking at the sky does not throw the item behind the player. A
camera looking straight up or down puts the item right below the eye. The object belongs to the
interior if one is open, or else to the exterior cell at the grid center.

How a spawned object is named, built, and saved is on the [runtime state](../saves/runtime-state.md)
page.

## HUD

### In OpenSky

The vanilla `hudmenu.swf` bridge listens for target changes. It only stores the new target. The
renderer applies the prompt, the compass markers, and the heading together between frames. The
prompt is built when the target changes, and each frame of follower command mode. "Activate" perk entries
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

Without a target the prompt is hidden. The HUD only listens. It is not a second interaction system.
