---
type: Game Behaviour
title: Creation Club
description: What the Creation Club store movie calls on the game: the codeObj object, the calls it makes, and how it closes.
tags: [game, menu]
---

# Creation Club

The Creation Club menu is the game's store for paid add-ons. It needs the Bethesda.net service. The
game opens it from the main menu.

## The movie

`Interface\creationclubmenu.swf` holds one clip, `/CreationClub_mc`, with the class
`CreationClubMenu`. It does not call the game through GameDelegate. Its constructor makes
an empty object, `codeObj`, and the game fills that object with functions. Measured on
the install, the movie calls these:

| Group | Calls |
| --- | --- |
| Store and login | `InitCreationClubMenu`, `PurchaseMod`, `DownloadCreation`, `DownloadAll`, `LoadThumbnail`, `PopulateEULA`, `AcceptLegalDoc`, `attemptLogin`, `createQuickAccount`, `EnterCreditsScreen`, `EnterDetailsScreen`, `onLoginScreenOpen`, `onLoginScreenClose`, `onDisplayImage`, `UnregisterImage` |
| Text fields | `startEditText`, `endEditText` |
| Sound | `PlaySound`, `PlayOKSound` |
| Closing | `confirmCloseManager`, `attemptCloseManager` |

After it fills `codeObj`, the game calls `onCodeObjectInit(language)` on the clip, with
`"en"`. The movie then runs its `Init` on the next frame. Before the menu goes, the game
calls `ReleaseCodeObject`.

Escape closes the menu. In the movie, Escape calls `onExit`, which calls
`codeObj.confirmCloseManager`.
