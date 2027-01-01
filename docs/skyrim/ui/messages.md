---
type: Game Behaviour
title: Messages, notifications, and help messages
description: How a MESG record becomes text, and how notifications, help messages, and message boxes
  reach the screen and answer scripts.
tags: [engine, ui, scripting]
---

# Messages, notifications, and help messages

A `MESG` record is either a notification (one line at the top left of the HUD) or a message
box (a modal window with buttons). Scripts show them with `Message.Show`,
`Debug.Notification`, `Debug.MessageBox`, and `Message.ShowAsHelpMessage`. The record layout
is on the [message records](../formats/messages.md) page.

## Building the text

1. The `DESC` text is looked up in the `.dlstrings` table. Boxes, notifications, and help messages
   show only this text. The `FULL` title, from the `.strings` table, shows only on the help pages.
2. `Message.Show` passes up to nine floats. Each `%[flags][width][.precision]f` token takes
   the next one, in order. A missing argument is 0, as the defaults of `Show` are. `%%` is a
   percent sign. A `%` that starts no token stays as it is.
3. A message whose `QNAM` names a quest gets its alias tags filled, such as
   `<Alias=Target>`, with the same rules as [journal](journal.md) text.
4. A message box shows only the buttons whose conditions pass. Each keeps its `MESG` index. When
   none passes, an OK button follows the hidden ones, so its index is their number. A record with no
   buttons gets OK at index 0.
5. Text is cut at 1,023 characters [likely].

### Line ends

The strings of the game end a line with a carriage return and a line feed, and a movie makes a line
break of [each of the two](as2-display-runtime.md#text). So some menus first change each carriage
return to one space, and the line feed stays:

- the text of every message box, also from `Debug.MessageBox`,
- the text of a help topic, in the help window and in the journal's Help and Creation Club lists,
- [books and notes](books.md).

Example: the Warrior Stone's text has two line ends between its sentences. The box shows one empty
line there.

Button labels, titles, notifications, help messages, and loading screens keep their carriage
returns, so a pair gives two breaks there.

## Notifications

A notification shows for its `TNAM` seconds.

## Help messages

`Message.ShowAsHelpMessage(event, duration, interval, maxTimes)` shows a message until the
player does the input event, such as `Jump`. Rules:

- One help message shows at a time. A new one replaces the old one.
- It shows for `duration` seconds, waits `interval` seconds, and shows again. A duration of 0
  or less keeps it on screen until the event.
- `maxTimes` caps how often it shows. 0 or less means no limit.
- Once the player does the event, the event is done. No help message for it shows again until
  `Message.ResetHelpMessage(event)`.
- Event names match without case.

What counts as doing the event:

- The event is the control name the input maps to in the control map of the current input
  context. Inside a menu, the mouse maps to menu events, so it cannot end a `Look` message.
- `Look` comes from the mouse whenever it moves at all; there is no minimum. It also comes from
  the gamepad's right stick when the stick is outside its dead zone.
- An input whose control group is disabled gets no name, so it ends nothing. In the opening ride
  movement and fighting are disabled, but looking is not, so turning the view ends the `Look`
  message at once.
- Once an event is done, a later `ShowAsHelpMessage` for it does nothing, even when its message was
  not the one on screen.

The opening cart ride shows "Use [Look] to look around." with the `Look` event (`QF_MQ101_0003372B`
calls `ShowAsHelpMessage` with it), so it stays until the player looks around.

## Message boxes

A box pauses the world. The HUD stays as it is behind the box, with the crosshair and the
activate prompt. One box shows at a time. Later ones wait in order, and the world resumes when
the last one closes.

- `Message.Show` on a box suspends the calling script. When the box closes, the call returns the
  `MESG` index of the picked button.
- `Debug.MessageBox` gets one OK button and returns at once; no script waits.
- No key cancels a box, also not one with only an OK button. Escape and Tab do nothing.
- The buttons stand in one row, whatever their number. There is no limit, so a long row makes the
  box wider. Only the list of reasons to report a mod is a column.

What answers a box depends on whether a gamepad is connected when the box opens:

| | No gamepad | Gamepad |
| --- | --- | --- |
| Focus at first | No button | The first button |
| Arrows, WASD, the stick | Nothing | Move the focus to the nearest button that way, without wrapping |
| Enter, Space, Activate, the gamepad's Accept | Nothing | Pick the button with the focus, on the press |
| Mouse | Picks the button under it, on the press | The same |
| Y, N, A | Pick the first button if it reads "Yes", the second if it reads "No", the third if it reads "Yes to All" | The same |

With the default keys A moves, so it never reaches the box. When the gamepad is lost while a box is
open, the focus stays and the keyboard works. The PC game shows no message for a lost gamepad.

`Interface\messagebox.swf` draws the box. The game calls `InitExtensions` once, and for each box:

1. `setMessageText(text, isHTML)`; only a crafting box sends true.
2. `setIsVertical(false)`; true only for the mod report list.
3. `setIsCancellable(false, -1)`.
4. `setButtons(gamepad, label, ...)`. The first value says whether a gamepad is connected. A hidden
   button is sent as one space, which the movie skips.

A picked button calls `buttonPress(index)`, where `index` counts every label that was sent.

The movie sizes the box from its text and labels
([fitting text and field](../formats/swf-text.md#fitting-text-and-field)):

- The width is the larger of the button row plus 40, and the widest line of the message plus 60.
- The height is the message, the buttons, and 70.
- Buttons stand 25 apart.
- When the box would reach below 85 % of the stage, the movie shrinks the message text to make it
  shorter.

## Help topics

The help menu (`Interface\tutorialmenu.swf`) shows one long help text. The topics are the
`MESG` records whose editor ID starts with `Help` and ends with `Long`, such as
`HelpAlchemyLong`. The
title is the record's `FULL` name and the text its `DESC`.

The game calls `InitExtensions` and `SetPlatform`, sets `/Menu_mc/TitleText`, assigns the text to
the `text` property of `/Menu_mc/HelpText`, and calls `ApplyButtonArt`. That function replaces each
`[Event]` tag, such as `[Activate]`, with the key: it calls `GetButtonFromUserEvent(event)`, which
answers with the key bound to that control. The exit button calls `CloseMenu`.

The game opens a topic from the Help page of the journal.
