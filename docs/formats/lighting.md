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

When one source is missing a value, OpenSky uses the other source.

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
after loading a save. While the player swims, the hand models come off: they leave when the
player's wet share reaches 0.7 of its height, and come back when swimming ends. The items stay
equipped. The time keeps burning while the torch is off, and a torch that runs out under water is
removed as usual. Its return sets the full time again, so a swim refills the torch.

OpenSky burns the player's torch by this rule. It sets the full time back on equip, when a save
loads, and when the player stops swimming. It does not take the hand models off while the player
swims, and it treats the whole swim as the time the hands are off.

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

Flag `0x002` marks a light that can be carried, such as a torch. OpenSky lists it as an
inventory item with its `FULL` name, value, and weight.

OpenSky adds `XRDS` to the radius, skips a light with a dimmer below 0.05, and fades each light
by the camera distance as above; a reference with header flag `0x10000` does not fade. An
exterior's lights fade by its worldspace's lighting template, else by 3500 and 4000. Each draw
takes at most 7 point lights. OpenSky does not blend the fade between rooms. A
portal-strict light lights a draw only when the draw's room is the light's room or shares a
portal with it; a draw that spans rooms takes it. A reference with flag `0x20000` adds no light
to terrain. OpenSky draws omni lights and the three shadow light types; a shadow spotlight
lights only its cone ([point light shadows](../rendering/shadows.md#point-light-shadows)). It does
not draw a light with any of these: flag `0x004` (negative), `0x200` (spot), `0x020` (off by
default), or a radius that is not a positive finite number. The shadow types are `0x400`
spot, `0x800` hemisphere, and `0x1000` omni
([UESP LIGH](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/LIGH)). A light with one
casts shadows, so it does not light an effect shape
([effect shapes](nif-materials.md#effect-shapes)).

The animation flags are `0x008` flicker, `0x040` flicker slow, `0x080` pulse, and `0x100`
pulse slow (xEdit dev-4.1.6). OpenSky reads the period as seconds per cycle, and a slow flag
doubles it. A flickering light gets smooth random brightness and moves by up to the movement
amplitude. A pulsing light follows a sine wave. The brightness swings by the intensity
amplitude, clamped to 0 to 1. [WARNING] The curve shapes, the period unit, and the slow factor
are OpenSky choices, not checked against the game. xEdit shows the period with a 0.01
display scale, and the game clamps the stored value to 0 to 1, so seconds per cycle is likely
wrong.

It is the player setting `rendering.lightAnimation`, also on the launcher's Graphics page.

## Placed lights (REFR)

A `REFR` `NAME` can point at a `LIGH` directly. Or `XEMI` can name a `LIGH` that a mesh
emits. When both exist, `XEMI` wins. `XRDS` (float32) adds to the winning `LIGH` radius; it
does not replace it. A light whose reference has flag `0x20000` does not light the landscape.
The position comes from the `REFR DATA`.
