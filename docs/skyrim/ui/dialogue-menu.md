---
type: Game Behaviour
title: Dialogue menu
description: The vanilla dialoguemenu.swf topic list and its measured contract, the text fields of a topic, the subtitle rules, and what ends a conversation.
tags: [game, ui, dialogue, menu, interaction, swf]
---

# Dialogue menu

This page covers how the player talks to an NPC in the game: the vanilla
`interface\dialoguemenu.swf` listing that speaker's topics, the response text and its subtitle.
Which topics are offered is on the [dialogue](../dialogue/runtime.md) page.

## A menu that leaves the world running

In vanilla dialogue the world keeps running while the player reads the list. The speaker keeps
breathing, walking, and being heard.

## The measured movie contract

The movie starts and ticks with zero faults and zero unimplemented opcodes, over 57 display nodes.

| Path | What it is |
| --- | --- |
| `/DialogueMenu_mc` | The menu, class `DialogueMenuObj` |
| `/DialogueMenu_mc/SpeakerName` | Who is talking |
| `/DialogueMenu_mc/SubtitleText` | The line being said |
| `/DialogueMenu_mc/TopicListHolder` | Frame labels `moveDown`, `moveUp`, `topicClicked`, `fadeListIn`, `slideListIn` |
| `/DialogueMenu_mc/TopicListHolder/List_mc` | Class `TopicList`, the topic rows |
| `/DialogueMenu_mc/ExitButton` | Frame labels `up`, `over`, `down`, `disabled` |

`DialogueMenuObj` has class constants for its states: `SHOW_GREETING` 0, `TOPIC_LIST_SHOWN` 1,
`TOPIC_CLICKED` 2, `TRANSITIONING` 3. The live instance has an `eMenuState` field. The movie's
own entry points do not set it. A movie whose state field disagrees with the screen answers keys
wrongly.

The list is the same CLIK family as the other menus. `TopicList` adds `UpdateList`,
`SetSelectedTopic`, `SetEntryText`, and `RepositionEntries` on a `BSScrollingList` base with
`EntriesA`, `iSelectedIndex` (-1 for none), `InvalidateData`, and `ClearList`. `iMaxItemsShown`
is 8 and `iNumTopHalfEntries` is 4. That is why the movie has eight `Entry` clips and keeps the
selection in the middle.

`SetSelectedTopic`'s argument is not the row index. After the selection moved down 2 rows,
calling it with the row index leaves the movie at row 0, and not calling it leaves the movie at
row 2.

Row fields are `text`, `topicIndex`, `topicIsNew`, and `responseHash`. The list draws a row
through the entry clip's own `SetEntryText`, not by reading named fields. `topicIsNew` is true
until the winning `INFO` has been said, read from its said-state.
`responseHash` carries the winning `INFO` FormID.

## Text

Measured on the install, each field comes from one of three string tables:

| Field | Table | Use |
| --- | --- | --- |
| `DIAL` `FULL` | `.strings` | The topic's name. A row shows it by default |
| `INFO` `RNAM` | `.strings` | The prompt. Replaces the topic text when present |
| `INFO` `NAM1` | `.ilstrings` | One response line the speaker says |

UESP on `RNAM`: "the player's response to a question (INFO with TCLT options). If present,
overrides the default text coming from the parent dialogue topic"
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/INFO>).

A row and a spoken line fill their text-replacement tags, such as `<Global=HirelingGold>` in a
hireling's prompt, as journal and message text do
(<https://ck.uesp.net/wiki/Text_Replacement>). The tags are read against the quest that owns the
topic, the `DIAL` `QNAM`.

The game fills two more tags from the speaker. `<CrimeGold>` is the player's bounty with the
speaker's crime faction: "\<CrimeGold\> will be text-replaced by the bounty amount"
(<https://ck.uesp.net/wiki/Creating_a_Custom_Crime_Faction>). A guard's pay row reads "I'll pay
off my bounty. (25 gold)". `<BribeCost>` is the gold the speaker asks as a bribe
(<https://ck.uesp.net/wiki/Tutorial:_Dialogue_Speech_Checks>), the same amount
[speech checks](../dialogue/speech-checks.md) test, in whole gold. A tag nothing fills stays as
written, as the Creation Kit page says of a tag that fails to parse.

## Subtitles

The HUD subtitle is `/HUDMovieBaseInstance/SubtitleTextHolder/textField`. The holder carries its
own art. The HUD's `SubtitleText` property is the field's bound variable. The vanilla movie ships
a sample text in this field.

Which lines get a subtitle:

- The player's own lines never get one.
- No line gets one when both `bGeneralSubtitles:Interface` and `bDialogueSubtitles:Interface` are
  off, or when its text is empty.
- A line shows only while its speaker is within `fMaxSubtitleDistance:Interface` of the player.

- A line shows only while its speaker is within `fMaxSubtitleDistance:Interface` of the player.
  The default is 1250 units; the INI can change it. A line whose `INFO` sets flag `0x200` (force
  subtitle) skips this test.

- Forced lines sort ahead of the others; after that, nearer speakers come first.
- The HUD subtitle needs `bGeneralSubtitles`. With `bShowSubtitleSpeakerName` on, the speaker's name
  comes first, in the colour `iSubtitleSpeakerNameColor`.
- A line from the actor the player talks to also goes to the dialogue menu's subtitle when
  `bDialogueSubtitles` is on.

Two settings choose the lines. Dialogue subtitles cover the conversation the player is in.
General subtitles cover lines that scene actors say nearby, shown on the HUD for the line's
length.

### What ends a conversation

A goodbye line is not the only end. The game also ends the conversation and closes the menu
when one of these happens:

| Event | Example |
| --- | --- |
| The player is put somewhere new | A load door, a script's `MoveTo` on the player, being sent to jail, serving time, or fast travel. A move inside the same cell counts too, with or without a loading screen |
| The speaker dies | Another actor kills it while the menu is open, because the world keeps running |
| The speaker stops being a full actor | It unloads, is disabled, or its AI package is stopped and reset |
| Another actor force-greets the player | The new speaker takes over the menu |

So an arrest line without the goodbye flag still leaves no menu open in the jail cell: the move
to the cell ends the conversation. The game does not end a conversation because the player walks
away from the speaker; only the player's cancel key does that. Opening the barter, gift,
container, or journal menu from the conversation does not end it.

```mermaid
flowchart LR
    move[Player is moved] --> endc[Conversation ends]
    death[Speaker dies] --> endc
    gone[Speaker unloads or is disabled] --> endc
    endc --> close[Dialogue menu closes]
```
