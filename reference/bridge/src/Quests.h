// Reports the stage of the quests a check names, so a reference run can be followed by its
// quest progress, such as the opening ride's MQ101 stages.
#pragma once

#include <string>
#include <string_view>

namespace bridge {
/// `quest <EditorID>`: adds that quest to the ones each state reports.
void WatchQuest(std::string_view editorID);

/// The `quests` member of the state: each watched quest by editor ID, with whether the game
/// has it, whether it runs, and its current stage. Empty while no quest is watched.
std::string QuestState();
} // namespace bridge
