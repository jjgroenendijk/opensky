---
type: File Format
title: Visual effect records
description: Skyrim SE ADDN addon nodes and RFCT visual effects.
tags: [format, plugin, rendering]
---

# Visual effect records

`ADDN` is a particle system that a mesh attaches by index, such as a torch flame. `RFCT`
pairs effect art with an effect shader for a spell or a weather.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## ADDN

| Field | Type | Meaning |
| --- | --- | --- |
| `OBND` | 12 bytes | Bounds |
| `MODL` | model group | The particle mesh |
| `DATA` | uint32 | Node index that a mesh's addon-node extra data names |
| `SNAM` | FormID | `SNDR` loop sound |
| `DNAM` | 4 bytes | uint16 master particle system cap, uint16 flags (`0x1` master particle system, `0x2` always loaded) |

Without `DNAM` the cap and the flags are 0. With `0x1`, there is one copy of the node's model for
the `ADDN`: one shared master particle system. Each reference's addon node is an emitter position
in its list, and drops out when it is hidden or its reference unloads. Each emitter step spawns
the particles at the listed positions, from one particle pool, and shares the step's particle
count out over the active positions. At most 20 positions are active at once. When the emitter's
limit is below the number of positions, only the positions nearest one point emit, most likely the
camera. Where the game reads the cap is not known. Without `0x1`, each reference gets its own copy
of the model.

With `0x2`, the game loads the model when the game data loads, and with `0x1` builds the master
particle system then and never frees it. Without `0x2`, the master is built the first time a
reference needs it and freed when no reference uses it. The early texture loading of the
model's `MODT` hashes skips a node with `0x2`, because its model is already loaded.

OpenSky keeps one copy of the model for each reference, but with `0x1` only the 20 emitters
nearest the camera emit, counted over all master systems together. The others keep their live
particles and spawn no new ones. OpenSky does not read the cap. With `0x2`, OpenSky loads the
model when it builds the node table, before the first cell.

### Node index table

The game keeps one table from node index to `ADDN`, with a 16-bit size. Each `ADDN` joins the
table when it loads. Its `DATA` index is its slot, with two exceptions: index -1, and a slot that
a different `ADDN` already holds. Then the node takes the first empty slot, or a new slot at the
end when none is empty, and its `DATA` index changes to that slot. So the node that loads first
keeps its index.

A mesh's addon index is a slot in this table. An index past the end, or an empty slot, gives no
addon and no error.

OpenSky adds the nodes in load-order FormID order. That order is its own choice
([unverified values](../engine/unverified-values.md#world-time-and-sound)).

## RFCT

`DATA` is 12 bytes: an `ARTO` effect art, an `EFSH` shader, and uint32 flags (0x01 rotate
to face target, 0x02 attach to camera, 0x04 inherit rotation). A weather links an `RFCT`
through `WTHR NNAM`. For a weather only the art plays, and flag 0x04 means "turn with the
camera" ([weather visual effect](../engine/weather-events.md#weather-visual-effect)).
