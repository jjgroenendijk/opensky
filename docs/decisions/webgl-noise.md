---
type: Decision
title: webgl-noise for the snow sparkles
description: Why the snow sparkle shader carries a port of the public webgl-noise 3D simplex
  noise, which version it is, and the MIT licence text that must travel with it.
tags: [decision, dependency, rendering, snow, licence]
---

# webgl-noise for the snow sparkles

## Decision

- The snow sparkles use the 3D simplex noise from
  [webgl-noise](https://github.com/ashima/webgl-noise) by Ian McEwan (Ashima Arts). It is a
  short Metal port in the snow shading header, not a package.
- It is the 2011 version: the permutation `(34x + 1)x` modulo 289, the corner kernel
  `max(0.6 - r², 0)⁴`, and the sum times 42. The current upstream file uses
  `(34x + 10)x`, `max(0.5 - r², 0)⁴`, and 105, which gives other values.
- Its licence is MIT, which allows redistributing OpenSky's code with it. The notice below
  must stay with the port.

## Why

The game computes its sparkle noise in the shader with this exact function
([snow ground](../engine/terrain.md#snow-ground)). Whether a pixel sparkles depends on the
noise value passing a cut-off near the top of its range, so the share of sparkling pixels
depends on how the values spread. Another simplex noise scaled to -1 to 1 spreads wider:
OpenSky's earlier noise made about ten times as many sparkles as the game.

## Licence

```text
Copyright (C) 2011 by Ashima Arts (Simplex noise)
Copyright (C) 2011-2016 by Stefan Gustavson (Classic noise and others)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```
