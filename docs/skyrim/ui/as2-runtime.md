---
type: Game Behaviour
title: AS2 runtime
description: "What the ActionScript bytecode of the vanilla menu movies looks like: the census of init actions and classes, the shared library blocks, and the SWF version."
tags: [engine, swf, actionscript, ui, scaleform]
---

# AS2 runtime

Vanilla Skyrim menus are mostly class registration code. The vanilla movies hold 1,127
`DoInitAction` blocks against 2,163 timeline `DoAction` blocks, 455 `ActionExtends`, 456
`ActionInstanceOf`, 1,535 `addProperty` calls, 894 `ASSetPropFlags` calls, and 3,526 references to
`_global`. So the main result of running a vanilla movie's bytecode is not a frame. It is the set of
constructors left in `_global` and passed to `Object.registerClass`.

## One library per movie

`inventorymenu.swf`, `startmenu.swf`, and `hudmenu.swf` each carry byte-identical `DoInitAction`
blocks (8,490, 5,108, 3,621, 2,374, 2,974, 941, and 612 bytes, among others). So every menu has its
own copy of the CLIK library. Vanilla shares at the character level, through `ImportAssets2` for
fonts and `sharedcomponents.swf`, not through `_global`.
