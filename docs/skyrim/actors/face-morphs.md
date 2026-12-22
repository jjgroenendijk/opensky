---
type: Game Behaviour
title: Face morphs
description: The expression rules of a face - body weight, mood and combat goals, the emotion of a speaking actor, blinks, and eye movement.
tags: [game, facegen, morph, animation, actor]
---

# Face morphs

A face morph moves face vertices to make an expression, such as `Aah` for an open mouth. Each loaded
actor has its own named weights from 0 to 1. The file format is on the [TRI](../formats/tri.md)
page. How the head is found is on the [actor records](../formats/actors.md#facegen-paths) page.

## Body weight on the face

The expression TRI holds a `SkinnyMorph` target. A head built from its parts gets it once, when
the head is built, at weight 1 − body weight × 0.01. The body weight is `NPC_` `NAM7`, from 0 to
100, of the NPC that gives the face. Example: weight 0 gives 1, the thinnest face; weight 100
gives 0. A head loaded from a FaceGen file gets no `SkinnyMorph`: its file already holds the
weight. The player's head is built from parts, so it gets the morph too.

## Automatic expressions

Every loaded face blinks, and shows its fear, combat, mood, or the emotion of the line it says.
These weights are a third layer, added to the manual and lip weights and clamped like them.
The player's assembled face runs the same rules as an NPC's.

### Mood and combat

Each face moves toward one goal. The goal is the first rule that fits:

1. The actor flees: `DialogueFear` at 1.
2. An NPC in combat: `DialogueAnger` at 1 while it speaks, else `CombatAnger` at 1. The player
   shows `CombatAnger` at 1 while it draws or swings a weapon.
3. The emotion of the actor's last line, when it is not neutral. While the actor speaks, it is the
   line target of the `TRDT` emotion, at the emotion value out of 100. After the line the same
   emotion stays on its mood target, and the value moves toward 50.
4. The [scene emotion](../dialogue/scenes.md#emotion), when the actor plays in a scene and the
   emotion is not neutral, at the emotion value out of 100. It is the line target while the actor
   speaks, and the mood target while it is silent.
5. While the actor is silent: the `Mood*` target of the actor's `Mood` actor value, at 0.5. An actor
   that speaks shows nothing.

| Emotion or mood | Line target | Mood target | `Mood` value |
| --- | --- | --- | --- |
| Neutral | nothing | nothing | 0 |
| Anger | `DialogueAnger` | `MoodAnger` | 1 |
| Fear | `DialogueFear` | `MoodFear` | 2 |
| Happy | `DialogueHappy` | `MoodHappy` | 3 |
| Sad | `DialogueSad` | `MoodSad` | 4 |
| Surprise | `DialogueSurprise` | `MoodSurprise` | 5 |
| Puzzled | `DialoguePuzzled` | `MoodPuzzled` | 6 |
| Disgust | `DialogueDisgusted` | `MoodDisgusted` | 7 |

The target names were read from `malehead.tri` on the install. It has no `MoodNeutral` shape, so
a neutral mood shows nothing. The `Mood` order is the order of the `Mood*` slots in the
`SetExpressionOverride` list (<https://ck.uesp.net/wiki/SetExpressionOverride_-_Actor>).

A line's emotion does not end with the line. It ends when the actor's next line sets another one, or
when the actor's conversation ends. This is the same in the dialogue menu, inside a scene, and
outside one. Example: after a line with anger 80, the face shows `MoodAnger`, first at 0.8 and then
down to 0.5.

The face does not jump to a new goal. Every weight moves toward the goal at 2 plus the goal's
strength per second, where the strength is the goal's largest weight. So a full emotion fades in
over a third of a second, and a face with no goal relaxes at 2 per second. A weight closer than
one step snaps to the goal.

These rules never set
`CombatShout`.

### Emotion while speaking

In the game, a speaker's emotion value can jump to a random value around the line's value while it
talks. It reads the roll range and the timer from the game settings.

- Each actor keeps a current emotion value (0 to 100), a base value, and a change timer.
- When a line starts, the actor's emotion type and value come from the response's `TRDT` emotion
  type and value. That value is also the base value. Combat lines do the same. Starting dialogue
  also resets the timer.
- A new value is rolled only when the current value is exactly the neutral listening value
  (`iGameplayiSpeakingEmotionListenValue`, 50) and the timer has run out. The timer counts down
  only while the value is 50. This holds whether a line plays or not. The roll:
  - low = base − base × the minimum change percent / 100, and high = base + base × the maximum
    change percent / 100. Both percents are 100. Each part is rounded down to a whole
    number.
  - If low is below 0, low becomes 0 and high is not clamped. Otherwise high is clamped to 100.
  - The new value = low + a random whole number from 0 up to, but not including, high − low.
  - The timer is set to a random time between the game's minimum and maximum. Both are 1.5
    seconds, so the timer is a fixed 1.5 seconds.
- The value jumps straight to the rolled number. It does not step toward it.
- Between rolls the value stays where it is. Only after the line's voice time has run out does a
  value above 50 fall, by `iGameplayiSpeakingEmotionDeltaChange` (10) each update, and never
  below 50. A value below 50 is never raised.
- So a line whose value is not 50 never rolls again while it plays. A roll during a line needs
  the value to be exactly 50 first.
- The face shows the expression of the emotion type (types 1 to 7) at strength = value / 100. A
  neutral line takes its strength from the game's mood face value (50) and the `Mood` actor value.
- The Papyrus functions `GetEmotion` and `GetEmotionValue` return the current type and value.

Example: a line with emotion value 60 gives low = 60 − 60 = 0 and high = 60 + 60 = 120. Low is
not below 0, so high is clamped to 100. Each roll picks a value from 0 to 99, so a speaking face
moves a lot.

```mermaid
stateDiagram-v2
    [*] --> Quiet
    Quiet --> Speaking: line starts / type and value from TRDT, base = value, reset timer
    Speaking --> Speaking: value is 50 and timer done / roll value in [low, high), roll timer
    Speaking --> Speaking: update, value is 50 / timer -= frame time
    Speaking --> Settling: line ends
    Settling --> Settling: value above neutral / value -= step
    Settling --> Quiet: value at or below neutral
```

### Blinks

A blink closes `BlinkLeft` and `BlinkRight` together over `fBlinkDownTime` (0.04 seconds) and
opens them over `fBlinkUpTime` (0.14 seconds). The next blink comes a random time after, between
`fBlinkDelayMin` and `fBlinkDelayMax` (0.5 to 2.5 seconds). Each face rolls its own times, so a
crowd does not blink together. The wiki gives these four settings their meaning and units.

### Eye movement

The eyes drift to a new point every `fAIHeadTrackPickNewOffsetTimer` seconds (2). The point is
random inside the range of the emotion the face shows:

| Emotion | Settings |
| --- | --- |
| Anger | `fEyeHeadingMinOffsetEmotionAngry`, `...Max...`, `fEyePitchMinOffsetEmotionAngry`, `...Max...` |
| Fear | the same, ending in `Fear` |
| Happy | the same, ending in `Happy` |
| Sad | the same, ending in `Sad` |
| Any other, or none | the same, ending in `Neutral` |

Vanilla heading ranges are about -0.05 to 0.1, and pitch ranges are smaller; a sad face looks
down. `fEyePitchMaxOffsetEmotionSad`, `fEyePitchMinOffsetEmotionAngry`, and
`fEyePitchMinOffsetEmotionHappy` are not in `Skyrim.esm` and keep the wiki values.

The drift drives the `LookLeft`, `LookRight`, `LookUp`, and `LookDown` targets of the
expression TRI. A full weight is a turn of `fTrackEyeXY` (28 degrees) to the side or
`fTrackEyeZ` (20 degrees) up or down. Positive heading looks left and positive pitch looks up.

Source for every value: the Creation Kit wiki page "Category:Settings"
(<https://ck.uesp.net/wiki/Category:Settings>), read again from `Skyrim.esm`.
