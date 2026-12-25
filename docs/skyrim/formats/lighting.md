---
type: File Format
title: Interior lighting records
description: CELL XCLL, LGTM DATA and DALC, LIGH DATA and FNAM, and REFR light overrides.
tags: [format, plugin, cell, lighting, fog]
---

# Interior lighting records

These records set the light and fog of an interior cell, and the placed lights in it.

Sources:

- [UESP CELL and LGTM](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CELL)
- [UESP LIGH](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/LIGH)
- [xEdit TES5 definitions](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
- [xEdit common definitions](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas)

## CELL XCLL

`XCLL` is 92 bytes in current Skyrim SE records. The first 40 bytes are required. A shorter
record may stop at any field boundary after that. A cut inside the directional ambient
block does not move the offsets of later fields.

| Offset | Bytes | Value |
| --- | --- | --- |
| 0 | 4 | Ambient RGBX |
| 4 | 4 | Directional RGBX |
| 8 | 4 | Near fog RGBX |
| 12 | 4 | Fog near, float32 |
| 16 | 4 | Fog far, float32 |
| 20 | 4 | Directional XY rotation, int32 degrees |
| 24 | 4 | Directional Z rotation, int32 degrees |
| 28 | 4 | Directional fade, float32 |
| 32 | 4 | Fog clip distance, float32 |
| 36 | 4 | Fog power, float32 |
| 40 | 24 | Directional ambient +X, -X, +Y, -Y, +Z, -Z, RGBX each |
| 64 | 4 | Specular RGBX. Read, not used |
| 68 | 4 | Fresnel power. Read, not used |
| 72 | 4 | Far fog RGBX |
| 76 | 4 | Fog maximum, float32 |
| 80 | 4 | Light fade begin, float32 |
| 84 | 4 | Light fade end, float32 |
| 88 | 4 | Inheritance flags, uint32 |

The rotations are degrees, not radians. Real data shows this: `WhiteRunIntLightingTemplate`
stores XY = 180. As degrees this gives the expected direction.

## Lighting templates (LTMP and LGTM)

`CELL LTMP` is a FormID of a lighting template (`LGTM`). Each inheritance flag in `XCLL`
says "take this value from the template":

| Bit | Value | Bit | Value |
| --- | --- | --- | --- |
| `0x001` | Ambient | `0x040` | Directional fade |
| `0x002` | Directional | `0x080` | Fog clip |
| `0x004` | Fog colors | `0x100` | Fog power |
| `0x008` | Fog near | `0x200` | Fog maximum |
| `0x010` | Fog far | `0x400` | Light fade distances |
| `0x020` | Directional rotation | | |

`LGTM DATA` uses the same offsets 0 to 87 as `XCLL`. Offset 88 is reserved, not flags.
`LGTM DALC` is 32 bytes: six directional ambient RGBX values, specular RGBX, and Fresnel
float32. When `DALC` exists, it replaces the directional ambient block of `DATA`.

## LIGH

`DATA` is exactly 48 bytes:

| Offset | Bytes | Value |
| --- | --- | --- |
| 0 | 4 | Time, int32: how long a carried light burns, in seconds |
| 4 | 4 | Radius, uint32 |
| 8 | 4 | Color RGBX |
| 12 | 4 | Flags, uint32 |
| 16 | 4 | Falloff exponent, float32; 0 becomes 1 at load |
| 20 | 4 | FOV, float32; 0 becomes 90 at load |
| 24 | 4 | Near clip, float32. Skipped |
| 28 | 4 | Flicker period, float32; clamped to 0 to 1 at load |
| 32 | 4 | Flicker intensity amplitude, float32 |
| 36 | 4 | Flicker movement amplitude, float32 |
| 40 | 8 | Value (uint32) and weight (float32), used by a light that can be carried |

`FNAM` is the fade, a float32. Without it the fade is 1.

`SNAM` is a sound descriptor a placed light plays at the reference's position. It loops only if
the descriptor loops. It is not attached to a node, so it stays where it started. A light that is
not disabled or deleted starts it when its 3D finishes loading, when it is enabled while its cell
is attached, or when its cell attaches with its 3D already loaded. A sound already playing is
stopped first. It stops, with a 1 second fade, when the 3D is removed, the light is disabled, or
the cell detaches. The light's flags, "off by default" included, do not stop it. A light an actor
carries, such as a torch, does not play it.

The time is a carried light's burn time, in seconds. Only the player's light burns down; an NPC's
torch never does. The time left is kept on the equipped item, and is set back to the full time each
time the torch model is attached to the player's hand: on equip, on a rebuild of the player's
model, and when the torch comes back after swimming. So a torch equipped again starts from the full
time. The time left drops by the frame time in the player's own update, so not in a menu. A
sheathed torch still burns. At 0 or below, the torch is unequipped from that hand and one is
removed from the inventory, with no message and no other torch equipped. A negative time never runs
out. Example: a torch with time 240 equipped for 100 s, unequipped, and equipped again burns for
another 240 s.

A rebuild of the player's model is the worn-item build when the player's 3D loads again, such as
after loading a save.

When an actor starts to swim, a carried light in its hand comes off, drawn weapons or not. This
holds for the player and for every NPC. Only the model and the light go; the item stays equipped.
Weapons, shields, bows, and quivers keep their models.

- **Start:** the actor enters the
  [swimming state](../physics/ground-and-water-contact.md#when-swimming-stops). The left hand's
  light goes first, then the right hand's. The light goes out in the same step as the model, with
  no fade.
- **End:** the actor leaves the swimming state. The right hand's light returns first, then the left
  hand's, and the light is made again with the model. A swimmer that floats with a wet share under
  0.7 is still in the swimming state, so its torch stays off.
- **The player** loses and regains the torch in the first-person and the third-person model
  together, whichever view is on.
- **A torch equipped during a swim** gets no model and no light until the swim ends.
- **An actor with a water-walking effect** keeps its torch.

The player's time keeps burning while the torch is off, and a torch that runs out under water is
removed as usual. Its return sets the full time again, so a swim refills the torch.

The game sets flag `0x001` itself when the light's model is set up, from the model's nodes,
so the record's value does not matter. Flag `0x020` makes a light that no actor holds skip
creation. Flag `0x2000` ("portal strict") limits the light to objects in the rooms that the
portals reach. With flag `0x004` (negative), each
colour channel is multiplied by -1/255 instead of 1/255. A radius of 0 or less becomes 0.1.
The shadow flags set the light's cone: `0x400` uses the reference's field of view in degrees
times π/180, `0x800` uses π, and `0x1000` uses 2π. The cone, the near clip, and the falloff
exponent shape only the shadow map. The lit shader's falloff is `1 - saturate(d / r)^2`. The
INI attenuation settings fill in fields on the light, but the shader never reads them. Nothing
reads flag `0x200` (spot light).

A light's colour is the `LIGH` colour times its dimmer: `FNAM` (fade) plus the reference's
lighting fade offset. One byte of the reference's light data forces the dimmer to 0. A hidden
light, a dimmer below 0.05, a light sphere fully outside the view, and a light past the light
fade end are skipped. Every frame, with `d2 = camera distance^2 - radius^2`, the colour is
multiplied by `1 - (d2 - start^2) / (end^2 - start^2)`: 1 before the start, off past the end.
An interior takes the start and end from the room template it stands in, blended between
rooms, else from its lighting (`XCLL`), or from its lighting template with the light fade
inherit flag. An exterior takes them from its worldspace's `LTMP` lighting template when it
has one. Otherwise two INI distances give them: the start, and the start plus a range, 3500 and
4000 with the shipped INI. A reference flag, likely "never fades", skips this fade.

Placed lights light exterior cells as they light interiors, with the same limits: up to 16
lights in one pass, of which at most min(count − 1, 7) are point lights, and at most 4 shadow
lights.

Flag `0x002` marks a light that can be carried, such as a torch.

The shadow types are `0x400` spot, `0x800` hemisphere, and `0x1000` omni
([UESP LIGH](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/LIGH)).

The animation flags are `0x008` flicker, `0x040` flicker slow, `0x080` pulse, and `0x100`
pulse slow (xEdit dev-4.1.6). [Light animation](light-animation.md) gives what each flag does to the
brightness and the place of a light. xEdit shows the period with a 0.01 display scale, and the game
clamps the stored value to 0 to 1.

### A light in a hand

The model of a held light is the `LIGH` record's own `MODL`, in every view. There is no separate
held or first-person model. The four carried lights of the game all use `Weapons\Torch\torch.nif`.
The flame is part of that file: two particle systems (fire and embers), a glow mesh, and a heat haze
card.

- **Where the model hangs:** on the skeleton node that its `Prn` extra data names. For `torch.nif`
  that is `SHIELD`, a child of the left hand bone. The model root's own position, turn, and scale
  are reset first. A light in the right hand always hangs on `WEAPON`. A model without `Prn` hangs
  on the actor's root. First person, third person, and NPCs follow the same rule.
- **Where the light shines:** from the model's node `AttachLight`, at the flame end of the torch. A
  model without that node gets the light on its root.
- **When it shows:** from the moment it is equipped, or the actor's model is built, until it is
  unequipped, the actor starts to swim, or the actor is reset. Drawing and sheathing change nothing,
  so a torch burns in the hand while the weapons are away. A torch equipped during a swim shows when
  the swim ends.
- **Values:** the radius and the fade come from the record alone. No reference adds to them. Flag
  `0x020` does not stop a held light. The player's held light flickers by
  the same [formula](light-animation.md#brightness-and-movement).
- **Shadows:** the record's shadow type flags decide, for the player and for NPCs. `Torch01` has
  none of them, so it casts no shadow. Of the four carried lights only `Torch01Shadow` does (omni).
- **The player's two bodies:** each has its own torch model and its own light. Only the light of the
  body in view is on, and a change of view swaps them. So one torch never gives two lights.

## Placed lights (REFR)

The game makes a placed light only for a `REFR` whose `NAME` is a `LIGH`. `XRDS` (float32) adds to
the `LIGH` radius; it does not replace it. A light whose reference has flag `0x20000` does not light
the landscape.

`XEMI` never makes a light. On a mesh it gives the emissive colour of the materials with the external
emittance flag. On a `LIGH` reference it can name a region.

The light hangs on the node `AttachLight` of its record's model. Without a model or that node it
hangs on the root, which has the reference's position, rotation, and scale. The rotations of the
nodes count too. A spot, hemisphere, or omni shadow light takes its place and its full rotation from
there in each frame, so the node's rotation also turns the cone, and an animated node turns it as it
plays.

### The model of a placed light

The game shows the model of every placed `LIGH` that has one. A light without a model gets an empty
node. The model takes its collision from its NIF, as any placed object does; `torch.nif` has a
movable body of mass 5 on the weapon layer. Flag `0x002` does not decide whether the model shows. It
only picks the [fade distance](../rendering/object-fade.md#the-multiplier): that of an item with the
flag, that of an object without it.

A disabled reference has no model and no light. Two other flags switch only the light off, and the
model stays:

- **Record flag `0x020`** (off by default): the game makes no light.
- **Reference header flag `0x80`** (light off): the game makes no light, hides the node `TorchFire`,
  sets the emissive colour of the lighting shader shapes below the root's child nodes to black, and
  turns off the particles of the [add-on nodes](visual-effects.md#addn). In `torch.nif` the node
  `TorchFire` holds the flame, the embers, the glow, and the heat haze, so the stick is left.

The game itself puts a light in the state of flag `0x80` in three cases:

- a `LIGH` reference made during play, when its record has flag `0x020`;
- a `LIGH` reference placed below the water surface, when its model has a filled add-on node;
- a `LIGH` reference that physics moves under water. The light it had is removed.
