---
type: Subsystem
title: SWF shapes and bitmaps in OpenSky
description: How OpenSky tessellates fills and strokes, aligns shape bits, expands morph shapes,
  and reads bitmaps.
tags: [format, swf, ui, shape, bitmap]
---

# SWF shapes and bitmaps

The shape and bitmap tags are on [the Skyrim page](../../skyrim/formats/swf-shapes.md).

## Shape tags

OpenSky accepts focal radial gradients in any version.

When a StyleChangeRecord brings new style arrays, OpenSky joins all arrays into one list and
shifts the indices. So an index means the same style for the whole shape.

OpenSky also aligns before the GRADIENT after a fill's MATRIX, and before `NumFillBits` after
the style arrays. All vanilla shapes parse under this rule.

## Tessellation

OpenSky turns each shape into a triangle list in twips, grouped by fill style.

- Quadratic edges are split into equal steps. The step count comes from how far the control
  point is from the middle of the chord. The tolerance is 1 twip and the cap is 64 steps.
- FillStyle0 is the fill on the left of the edge direction. FillStyle1 is on the right
  (spec p. 128). For each fill, FillStyle1 edges go in forward and FillStyle0 edges go in
  reversed, so the outline has one direction. An edge with the same fill on both sides
  cancels out, so inner edges never split a fill.
- Triangles come from a sweep over horizontal bands. Bands split at every segment end `y`.
  The fill rule picks the spans, and each span becomes two triangles. Holes and separate
  outlines need no special handling. The fill rule is even-odd, or nonzero winding when
  DefineShape4 sets `UsesFillWindingRule`.
- Strokes are cut after the fills and drawn over them (see below).

## Strokes

- Edges with the same line style chain into one path when an edge starts where the last one
  ended. A path whose last point is its first is closed.
- Each straight piece of a path becomes a quad as wide as the line. A curve is flattened
  first, as for fills.
- Between two pieces that turn, the join fills the gap on the outer side. A round join is a
  disc. A bevel join is one triangle. A miter join runs to where the two outer edges meet,
  and bevels when that point is further than the limit times half the width.
- An open path gets a cap at each end. A round cap is a disc, a square cap reaches half the
  width past the end, and no cap stops at the end. A closed path has no caps; its first
  corner gets a join unless `NoClose` is set.
- A line thinner than one pixel draws one pixel wide, which is how Flash draws a hairline.

## Morph shapes

OpenSky reads the MORPHGRADIENT count as GRADIENT packs it.

`openskycli swf sweep` shows that no vanilla movie holds a morph shape. A form pair with
different edge counts fails to parse and loses only its own character.

OpenSky turns each pair of morph and ratio into a plain shape character with a free id, and
points the placements at it. A move that only changes the ratio then swaps the shape at that
depth, and every later step draws shapes alone.

## Lossless bitmaps

OpenSky treats color-mapped Lossless2 as not premultiplied until data shows otherwise.

## JPEG bitmaps

OpenSky removes the wrong `FF D9 FF D8` prefix.

## Vanilla shapes and bitmaps

All 2,677 vanilla shapes are tessellated. They give 2,195,435 triangles.
