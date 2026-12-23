---
type: File Format
title: SWF display list
description: PlaceObject 1-3, RemoveObject, MATRIX and CXFORM, clip layers, DefineSprite,
  FrameLabel, filters, blend modes, ExportAssets, ImportAssets, and loading other movies.
tags: [format, swf, ui, scaleform]
---

# SWF display list

A movie shows a list of placed characters, sorted by depth. Control tags change the list,
and `ShowFrame` shows it. This page covers those tags and the tags that link movies. The
container is on [SWF](swf.md).

References: Adobe SWF File Format Specification v19, chapter 3 "The display list"
(pp. 31-49), DefineSprite in chapter 13 (p. 233), and chapter 14 "Sharing fonts and other
assets" (pp. 285-286).

## Tags

| tag | name | body |
| --- | --- | --- |
| 4 | PlaceObject | `CharacterId` UI16, `Depth` UI16, MATRIX, optional CXFORM |
| 26 | PlaceObject2 | flag byte, `Depth` UI16, then the fields the flags select |
| 70 | PlaceObject3 | two flag bytes, `Depth` UI16, class name, fields, extras |
| 5 | RemoveObject | `CharacterId` UI16, `Depth` UI16 |
| 28 | RemoveObject2 | `Depth` UI16 |
| 1 | ShowFrame | empty |
| 9 | SetBackgroundColor | RGB |
| 39 | DefineSprite | `SpriteID` UI16, `FrameCount` UI16, its own tag stream |

PlaceObject2 flag byte, MSB to LSB: `HasClipActions`, `HasClipDepth`, `HasName`,
`HasRatio`, `HasColorTransform`, `HasMatrix`, `HasCharacter`, `Move`. The fields follow in
the reverse order: `CharacterId` UI16, MATRIX, CXFORMWITHALPHA, `Ratio` UI16, `Name`
STRING, `ClipDepth` UI16, then CLIPACTIONS ([SWF actions](swf-actions.md)).

PlaceObject3 adds a second flag byte, MSB to LSB: reserved, `OpaqueBackground`,
`HasVisible`, `HasImage`, `HasClassName`, `HasCacheAsBitmap`, `HasBlendMode`,
`HasFilterList`. The class name comes before the character ID. After the clip depth come
`SurfaceFilterList`, `BlendMode` UI8, `BitmapCache` UI8, `Visible` UI8, and an RGBA
`BackgroundColor`. Each filter's `FilterID` sets a fixed body size, except GradientGlow and
GradientBevel (size depends on `NumColors`) and Convolution (size depends on the matrix
size) (spec pp. 42-47).

## Filters

`SurfaceFilterList` starts with `NumberOfFilters` UI8. Each filter is a `FilterID` UI8 and a body
(spec pp. 42-47). FIXED is a signed 16.16 number, and FIXED8 a signed 8.8 number.

| FilterID | filter | body |
| --- | --- | --- |
| 0 | drop shadow | RGBA, `BlurX` FIXED, `BlurY` FIXED, `Angle` FIXED, `Distance` FIXED, `Strength` FIXED8, flags |
| 1 | blur | `BlurX` FIXED, `BlurY` FIXED, `Passes` UB[5], 3 reserved bits |
| 2 | glow | RGBA, `BlurX` FIXED, `BlurY` FIXED, `Strength` FIXED8, flags |
| 3 | bevel | 27 bytes |
| 4, 7 | gradient glow, gradient bevel | `NumColors` UI8, then 5 bytes a colour and 19 more |
| 5 | convolution | `MatrixX` UI8, `MatrixY` UI8, then FLOATs and a flag byte |
| 6 | colour matrix | 20 FLOATs |

The flags byte of a drop shadow, MSB to LSB: `InnerShadow`, `Knockout`, `CompositeSource`, then
`Passes` UB[5]. A glow has `InnerGlow`, `Knockout`, `CompositeSource`, and `Passes` the same way.
`Angle` is in radians and the blur and distance in pixels.

### Filters the game draws

- The game draws blur, drop shadow, glow, bevel, and colour matrix. It does not draw gradient glow,
  gradient bevel, or convolution.
- Blur is drawn only when `BlurX` or `BlurY` is above 1.
- An object keeps at most 4 filters.
- `Passes` runs from 1 to 15, and 0 counts as 1.
- Drop shadow, glow, and bevel follow the inner, knockout, and hide-object flags.
- On a text field only blur, drop shadow, and glow work. The first shadow or glow is used. A glow
  after a shadow adds only its colour and its blur size.

## Blend modes

A blend mode says how an object's colour mixes with the picture behind it.

| `BlendMode` | Result in the game |
| --- | --- |
| Normal, layer | Normal alpha |
| Multiply | Multiplies, with the source faded to white by its alpha |
| Lighten | The larger value; the alpha does not weigh it |
| Darken | The smaller value, with the source faded to white by its alpha |
| Add | Background + source × alpha |
| Subtract | Background − source × alpha |
| Screen, difference, invert, overlay, hard light, or an unknown value | The same as normal |
| Alpha, erase | Nothing is drawn |

Example: a lighten object that is almost transparent still brightens the picture as much as an
opaque one.

## Place rules

From spec p. 34:

- `Move` clear and a character ID: place a new character at the depth.
- `Move` set and no character ID: change the object at the depth. Fields that are present
  replace old values; the others stay.
- `Move` set and a character ID: replace the character at the depth. The spec does not say
  what happens to fields that are absent. Flash and GFx keep the old values.
- RemoveObject and RemoveObject2 clear the depth. The character ID in tag 5 is not used.

## MATRIX and CXFORM

MATRIX (spec p. 23) is bit-packed and byte-aligned: `HasScale` UB[1] (then `NScaleBits`
UB[5] and two 16.16 SB values), `HasRotate` UB[1] (same shape), then `NTranslateBits` UB[5]
and two SB translations in twips:

```text
x' = x * ScaleX + y * RotateSkew1 + TranslateX
y' = x * RotateSkew0 + y * ScaleY + TranslateY
```

CXFORM and CXFORMWITHALPHA (spec pp. 24-25) are also byte-aligned: `HasAddTerms` UB[1],
`HasMultTerms` UB[1], `Nbits` UB[4], then the multiply terms (R, G, B, and A for the alpha
form, as SB[Nbits], 8.8 fixed point, so divide by 256), then the add terms (same width,
-255 to 255, so divide by 255). The result is `clamp(color * multiply + add, 0, 1)` on
straight (not premultiplied) alpha. Nested transforms combine as:

```text
multiply = outer.multiply * inner.multiply
add      = outer.multiply * inner.add + outer.add
```

## Clip layers and sprites

A placement with `ClipDepth` draws no color. It masks every placement at depths
`(depth, clipDepth]`. Clip ranges can overlap.

A DefineSprite has its own timeline. A placed sprite draws its children with the parent's
transform and color transform applied. Vanilla
nesting is shallow.

## FrameLabel (43)

| field | type | notes |
| --- | --- | --- |
| Name | STRING | the label |
| NamedAnchor | UI8 | only when a byte is left in the body |

The tag length decides whether the anchor byte is there. This is how both SWF 5 and SWF 6
movies frame the tag. A label names the frame it appears in. Label lookup tries an exact
match first, then ignores case, because ActionScript before SWF 7 ignores case and authors
mix it. Labels are the targets of `gotoAndStop("label")` and `ActionGoToLabel` (0x8C, used
80 times in 4 vanilla movies).

## ExportAssets (56)

The body is `Count` UI16, then `Count` pairs of `CharacterId` UI16 and `Name` STRING. It is
the ImportAssets body without the URL.

This is the linkage table. `Object.registerClass(linkageName, constructor)` binds a class to
a name, and only this tag says which character has that name. Without it, a movie's classes
can never be placed. `MovieClip.attachMovie` uses the same table.

## ImportAssets (57) and ImportAssets2 (71)

The body is `URL` STRING, then (ImportAssets2 only) two reserved bytes (1 and 0), `Count`
UI16, and `Count` pairs of `CharacterId` UI16 and `Name` STRING. The importing movie uses
those character IDs as if it defined them. The real character is in the source movie.

Vanilla movies import their fonts from the font library movies. So an edit text's `FontID`
usually names a character the movie does not define.

## Imported sprites

Movies also import sprites. For example, `inventorymenu.swf` places `ItemCard_mc` (87),
`InventoryLists_mc` (89), and `BottomBar_mc` (90) but defines none of them.

## Loaded movies

A movie can also load another movie at run time with `MovieClipLoader.loadClip(url,
target)`. In the vanilla interface, only `startmenu.swf` does this. It loads
`BethesdaNetLogin.swf` into `_LoginHolder_mc`, and then uses
`_LoginHolder_mc.LoginMenu_mc` and the class `BethesdaNetLogin`.

## Vanilla display lists

On the main timelines and in each sprite's first frame: 0 PlaceObject, 5,926 PlaceObject2,
281 PlaceObject3, 3,202 `ShowFrame`, 3,971 sprites, 30 clip layers, 53
`SetBackgroundColor`. There are no moves and no removals in frame 1. The main timelines
place 130 characters at frame 1, and 5 movies place nothing. Frame 1 has 233 filters, 25
blend modes, and 122 CLIPACTIONS blocks.

## Buttons

DefineButton2 (34) defines a button character (spec v19, pp. 226-228):

| field | type |
| --- | --- |
| `ButtonId` | UI16 |
| flags | UI8: 7 reserved bits, then `TrackAsMenu` |
| `ActionOffset` | UI16, from the start of this field to the first condition; 0 when none |
| `Characters` | BUTTONRECORDs, ended by a 0 byte |
| `Actions` | BUTTONCONDACTIONs |

A BUTTONRECORD starts with a flag byte, MSB to LSB: two reserved bits, `HasBlendMode`,
`HasFilterList`, and the states it shows in: `HitTest`, `Down`, `Over`, `Up`. Then come
`CharacterId` UI16, `PlaceDepth` UI16, a MATRIX, and a CXFORMWITHALPHA. A filter list and
a blend mode byte follow when their flags are set.

Inside the button a BUTTONRECORD acts like a PlaceObject tag (spec p. 193). It has no `Ratio`
field, so a morph shape it places shows its start form, which is ratio 0.

The records with the `HitTest` state are never displayed. They define the button's active area.
The area need not be a rectangle and need not match what the button draws. The pointer is inside the
button only when it is inside one of these shapes, and every transition below tests this area
(spec pp. 193-194). A button with no such record has no active area.

A BUTTONCONDACTION starts with `CondActionSize` UI16 (0 on the last one), then two flag
bytes, then an action stream. The first byte holds 8 transitions, MSB to LSB:
`IdleToOverDown`, `OutDownToIdle`, `OutDownToOverDown`, `OverDownToOutDown`,
`OverDownToOverUp`, `OverUpToOverDown`, `OverUpToIdle`, `IdleToOverUp`. The second byte
holds a key code in its top 7 bits and `OverDownToIdle` in the lowest bit.
