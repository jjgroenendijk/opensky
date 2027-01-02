---
type: Decision
title: iPhone app beside the Mac app
description: How the iPhone app shares the engine with the Mac app, which parts iOS leaves out, and why
  the player copies the game files into the app's Documents folder over a cable.
tags: [decision, platform, ios, build, io]
---

# iPhone app beside the Mac app

`OpenSkyPhone` is a second app target over the same engine package. It needs iOS 26 and is built for
iPhone only. The Mac app stays a native AppKit app
([native macOS app](native-macos-app.md)); Catalyst is not used for either.

## Decision

- The iPhone app links the package product `OpenSkyPhoneModules`. It holds every engine module
  except `macOnlyModules` in `src/Package.swift`: those start other programs or drive the Mac
  window.
- `CASTCEncoder` is linked on the Mac only, and on iOS the ASTC encoder throws. The first iPhone
  version converts no assets, so it needs no ASTC encoder.
- The screens around the game use SwiftUI, because it gives text sizes, safe areas, and both
  orientations without extra code.
- Both apps use one bundle identifier, so the settings code is the same.
- Both apps start and run the game through `GameRun` in `OpenSkyPlay`. It holds the session, the
  menus, and the world load, and asks the screen for what differs through the `GameScreen` protocol.
- The iPhone app has the entitlements for a higher memory limit and a larger address space, because
  it maps every archive and streams the original textures.
- The game runs on a device only: the simulator SDK has no Metal 4. `make build-phone` builds every
  engine module and the app for a device, and `make build-phone ARGS=app` only the app.

[Touch controls](../ui/touch-controls.md) describes the input, and
[iPhone checks](../tools/iphone-checks.md) how to check and measure the app from a Mac.

## The game files

iOS gives each app its own folder and has no Steam install to find. The app shares its Documents
folder (`UIFileSharingEnabled`), so a computer on a cable can copy files into it:

- On a Mac, Finder lists OpenSky in the Files tab of the iPhone.
- On Windows, the Apple Devices app lists OpenSky under Files. Windows Explorer shows only photos,
  so the app says so.
- On the iPhone, the Files app shows the same folder under On My iPhone.

An app cannot change how Finder or Apple Devices draw this list. The app puts a text file in the
folder whose name says what to drop there, so the place is clear before the first copy. Apple's
pages for [Finder](https://support.apple.com/en-us/119585) and
[Apple Devices](https://support.apple.com/en-us/120402) describe the steps.

The player may drop the install folder, only its `Data` folder, or the loose files. The app searches
Documents and two folder levels below it. It saves no path, because iOS can move the app's folder
when the app is updated.

## Leaving the screen

iOS stops an app soon after it leaves the screen, and may end it without notice.

- `GameRun.leaveScreen()` opens the pause menu and freezes the simulation clock.
  `returnToScreen()` lets the clock run on, so no time is lost or gained.
- When the app goes to the background, it saves into an autosave slot, if the game allows a save
  then. `beginBackgroundTask` gives the save the seconds it needs.
- The save takes its picture before the first wait, because iOS allows no GPU work in the
  background.

## Sound

The audio session is `soloAmbient`, so the sound follows the phone's silent mode, as in other
games. A call or a headphone change stops the audio engine. `WorldAudioEngine.restart()` starts it
again. Each player node drops its buffers first, so no sound plays twice. A stream goes on from the
chunk that was playing, so at most one chunk (about 0.75 s) is heard again.

## Waiting for a load

The phone takes longer to load than a Mac, and a black screen looks like a fault. So each wait says
what it is for:

- Before the game, the load screen counts each stage by the time it took in the last load
  (`WorldLoadTimeline.dataFraction`). The first load on a phone has no times yet and counts every
  stage the same.
- In the game, `GameRun.loadingNotice` names the wait until the first frame, and under each dark
  cover or loading screen. Outdoors it counts the cells of the near grid. The touch buttons stay
  hidden meanwhile.

## Graphics

The first start sets the iPhone preset (`PhoneGraphics`) once. A later choice of the player stays.
The preset takes the values of the game's own `Low.ini` and changes what a phone needs lower:

| Setting | Value | Why |
| --- | --- | --- |
| Render scale | 50%, spatial upscaler | the screen has 3 million pixels; the work per pixel is the largest cost |
| Frame rate cap | 30 fps | an even rate, and less heat |
| Ambient occlusion, depth of field, snow subsurface | off | each is one or more passes over the whole screen |
| Water depth | off | needs a copy of the depth buffer |
| Focus shadows, shadows from lights | off | each draws the scene again from a light |

The Graphics page is on the start screen and behind the menu button of a running game. The game
stands still under the page, and the changes apply when the page closes. The cell grid and the
terrain distances apply at the next start. Number options offer the values the
game's four preset files use, because a slider over such a large range cannot be set by finger.

## Heat and low power mode

A hot phone slows its own processor, so the frame rate would drop at once. OpenSky lowers its load
first, in steps (`LoadRelief`), and goes back when the phone cools. The steps follow the heat level
iOS reports, which changes slowly, so no extra delay is needed. Low power mode counts as the first step.

| Step | iOS heat level | Most it draws |
| --- | --- | --- |
| `light` | `fair` | 30 fps, shadows to 2000 units, render scale 67%, no screen-wide effects |
| `medium` | `serious` | shadows to 1200 units, render scale 50%, short grass, no shadows from lights |
| `strong` | `critical` | 20 fps, shadows to 600 units |

A limit only lowers what the player chose, and the saved settings do not change. A benchmark ignores
the heat, because it measures the settings it names.

## Memory and storage

- The automatic texture budget is a quarter of the smaller of two numbers: what Metal has left, and
  what iOS still lets the app take (`os_proc_available_memory`).
- A memory warning halves the budget, down to 256 MiB.
- Saves are in Application Support, which the phone's backup includes. Caches are in the caches
  folder, which no backup includes and which iOS may empty. The app then makes them again.

## The check

- The program file is not needed. The five official plugins, the base archives, and one voice
  archive are. Each missing file is named.
- iOS does not report when a cable copy ends. The app reads the total size every two seconds, and
  checks the files when it stops changing. A copy can keep a large file at zero bytes until the
  whole file has arrived, as seen with Apple's `devicectl` on iOS 27.3. So while an empty file is
  present the app waits three minutes, and a button starts the check earlier.
- A file counts as copied in part when an archive's file table or a plugin's top groups describe
  more bytes than the file has. A plugin cut exactly between two groups is not found.
- The Documents folder is left out of the iPhone backup. The player still has the files on the
  computer.
