---
type: Game Behaviour
title: Dialogue camera
description: How a conversation turns the first-person view to the speaker, and how looking away is limited while it lasts.
tags: [game, dialogue, camera]
---

# Dialogue camera

When a conversation starts in first person, the player turns to look at the speaker. The speaker
stops and faces the player. The camera does not move to a new place, and nothing is given back
when the conversation ends. Topic selection is on the [dialogue runtime](../dialogue/runtime.md) page.

## The turn to the speaker

The turn is set up once, when the conversation starts, and only in first person. In third person
the view does not turn, and the camera does not zoom or change its field of view.

| Quantity | Value | Setting |
| --- | --- | --- |
| Aim point | The speaker's look-at node, else its head node, else 0.9 of its height above its feet | |
| Eye | The first-person camera position, raised by the look-at offset | `fFirstPersonLookAtVertOffset` 0 |
| Duration | 1 second | `fDialogueRotationSecs:Dialogue` |
| Pitch offset | 0.17 radians (about 10 degrees) below the aim point | `fDialogueRotationPitchOffset:Dialogue` |

The target yaw is the direction from the eye to the aim point, taken the short way round, so a
speaker behind the player is a turn of up to 180 degrees. The target pitch looks at the aim point,
then 0.17 radians further down, so the face sits a little above the middle of the view.

The turn eases out. With `t` the share of the duration that has passed, the view is
`sin(t * pi / 2)` of the way from the start angles to the target angles. It moves fast at first
and slows down at the end. The player's body turns with the view, unless the player sits. The
camera position never changes, and the aim is not updated if the speaker moves.

```mermaid
flowchart LR
    start[Conversation starts] --> fp{First person?}
    fp -- no --> limits[Look limits only]
    fp -- yes --> turn[Turn view and body to the speaker over 1 s]
    turn --> limits
    limits --> stop[Conversation ends: the view stays]
```

## Looking away during a conversation

After the turn, looking further away from the speaker is slowed and then stopped. Let `a` be
the angle between the view's yaw and the direction to the speaker now. A yaw input that turns
away from the speaker is scaled:

| `a` | Scale |
| --- | --- |
| Up to the soft stop | 1 |
| Between the soft and the hard stop | `0.33 * (1 - (a - soft) / (hard - soft))` |
| Past the hard stop | 0 |

| Camera | Soft stop | Hard stop | Settings |
| --- | --- | --- | --- |
| First person | 20 degrees | 45 degrees | `fDialogueSoftStopAngle1P:Controls`, `fDialogueHardStopAngle1P:Controls` |
| Third person | 25 degrees | 55 degrees | `fDialogueSoftStopAngle3P:Controls`, `fDialogueHardStopAngle3P:Controls` |

The 0.33 is `fOutsideDialogueAngleRotationDampen:Controls`. Turning back toward the speaker is
never limited, and neither is looking up or down. With the mouse, the menu shows a pointer, and
the view turns only when the pointer is within 25 pixels of a window edge
(`fPCDialogueLookStart:Controls`), at speed 10 (`fPCDialogueLookSpeed:Controls`), in the
direction from the screen centre to the pointer.

`Skyrim.esm` also holds `fDialogZoomInSeconds`, `fDialogZoomOutSeconds`,
`fDialogFocalDepthRange`, and `fDialogFocalDepthStrength`. The game does not use them: there is
no dialogue zoom and no dialogue depth of field.

## The race menu portrait

The race menu does not use the dialogue camera. It has its own camera, which glides to a face
or body framing and back to the stored pose when the menu closes; see
[the race menu camera](../ui/race-menu.md#the-camera).
