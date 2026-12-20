---
type: Game Behaviour
title: Skyrim save: running state
description: What the game keeps in its save that an importer cannot use: a whole running world and its script stacks.
tags: [save, ess]
---

# Skyrim save: running state

The game keeps a whole running world in its save.

The game saves each running script stack with all its frames. On load it runs the version of a
function stored in the save when it differs from the installed script. A function that was
native in the save but is not native in the game cannot come back, and a variable whose type
changed stops its function. Frames on objects that are no longer valid do not resume. A wait
that is too long, and an update time too far in the past, become 1 second. Suspended stacks are
kept in a queue and come back with it. Health and death sit after the actor's process data
([change forms](../formats/ess-change-forms.md#actor-data-after-the-animation-part)).
