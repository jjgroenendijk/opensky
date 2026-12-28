---
type: Game Behaviour
title: The activate prompt
description: The text the HUD shows under the crosshair for each kind of target, with its lines, the
  lock level, stacks, commanded actors, and the picture of the key.
tags: [engine, ui, hud, interaction]
---

# The activate prompt

The prompt is one text. It goes to the [HUD movie](hud.md#the-activate-prompt), which reads it as
HTML. A line feed character joins the lines, not a break tag. Which target the game picks is on the
[interaction](../world/interaction.md) page.

## The text of each target

| Target | First line | Second line |
| --- | --- | --- |
| Loose item | `sTake`, or `sSteal` when taking it is theft | Name |
| Book | `sRead`. A spell tome uses Take or Steal | Name |
| Arrow or bolt that can be picked up | `sTake` or `sSteal` | Name |
| Activator | Its own verb, else `sActivate` | Name |
| Ash pile | `sSearch` | Name |
| Container | `sSearch`. `sUnlock` when locked. `sStealFrom` when it is theft, also when locked | Name |
| Corpse | `sSearch` | Name |
| Living actor | Talk or Pickpocket ([prompt of an actor](../world/interaction.md#prompt-of-an-actor)) | Name |
| Horse | `sRide` or `sSteal` | Name |
| Load door | `sOpen`, also when it stands open | Its destination |
| Other door | `sOpen`, or `sClose` while it is open or opening | Name |
| Bed | `sFurnitureSleep` | Name |
| Bed the player has no right to use | `sFurnitureSleep` | Name and `sOwned`: "Bed (Owned)" |
| Seat | `sSit` | Name |
| Crafting bench and other furniture | `sUse` | Name |
| Plant, `FLOR` | `sSteal` when it is theft, else its own verb, else `sActivate` | Name |
| Plant, `TREE` | `sHarvest` or `sSteal` | Name |
| A target only telekinesis can reach | Name | None |

No prompt shows for an arrow that cannot be picked up, an inaccessible door, a horse the player
cannot mount, and a plant that is harvested or has no produce.

- The red colour is part of the setting. `sSteal` holds `<font color='#FF0000'>Steal</font>`. "Steal
  from" and "Pickpocket" are red in the same way.
- A locked door shows `sUnlock`, whoever owns it, and also with the key at hand. The
  [exceptions](#a-locked-door-that-shows-open) show `sOpen` and no third line.
- A container whose record has the "show owner" flag puts "Owner's " before its name.
- The `Set Activate Label` text of a perk replaces the whole text, the name included.

## A stack

From two items up, the name is followed by a space and the count: "Take", "Iron Arrow (5)". One item
shows no count. A book never shows one. `sSteal` shows the count too.

## The third line

A target with the verb `sUnlock`, or a locked container that is theft, has a third line: the picture
`DiamondMarker`, then the name of the [lock level](../world/locks.md#levels). No space stands
between them. Example: "Unlock", "Chest", and the diamond with "Adept". "Requires Key" stands in the
same place. Having the key does not change the text.

An [empty container](hud.md#an-empty-container) shows the diamond and `sEmpty` there. This replaces
the lock level, also when the container is locked.

The picture is 10 wide and 15 high, stands on the baseline, and has a vertical space of 5.

## A locked door that shows Open

A locked door opens without a pick, and shows `sOpen`, when one of these is true:

- The `DOOR` record has the automatic flag.
- It is a load door from an interior to the outside, and the player or a faction of the player owns
  that interior. So the player can always leave their own house.
- The player is trespassing, and the load door leads to a place where they do not trespass.

## When the text changes

The text is built when the target changes. For the same target it is built again when:

- the player starts or stops sneaking;
- the player enters combat, but not when the player leaves it;
- the player opens or closes the door, harvests the plant, or grabs or drops an object;
- the dialogue menu closes, or Activate was disabled and works again;
- the cell changes.

Nothing rebuilds it when a container was emptied, when its lock was picked, or when another menu
closes. The old text then stays until the player looks away and back.

## Commands and dialogue

- While the player gives a follower an order, a living actor shows `sAttack` and its name. The
  follower itself does not. A container shows `sTakeAll` when it is unlocked and not theft.
- An actor that another one commands, such as a summon, has no verb. It shows only "Owner's Name" in
  English, and "Name - Owner" in other languages. A horse is not treated this way.
  - Every commander that still exists counts, not only the player. For the player, the owner is the
    name of the character. An owner without a name gives "'s Name".
  - This text wins over an order, over sneaking, and over a race that allows no dialogue. Only a
    fight with the player hides it.
  - Activate does nothing with such an actor while it lives, and plays the "failed" sound.
- While the dialogue menu is open, an actor shows its name alone. The
  [HUD mode](hud.md) of the menu hides the prompt, so the player does not see this.

## The picture of the key

`RefreshActivateButtonArt` takes one argument, the name of the key or button. With a gamepad in use
it is the gamepad's button. Otherwise it is the keyboard key, or the mouse button when no key is
bound. With nothing bound it is `undefined`, and the movie clears the picture.

The movie loads the picture with the name of the key and `.png`, such as `E.png`. It scales the
picture to a height of 26 and keeps the proportions, with the width rounded down. A key with no
picture shows none.
