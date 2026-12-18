#include "Quests.h"

#include <algorithm>
#include <cctype>
#include <format>
#include <set>

namespace bridge {
namespace {
std::set<std::string> watchedQuests;

// An editor ID is letters, digits, and underscores, so it needs no JSON escape.
bool IsEditorID(std::string_view text)
{
    return !text.empty() && std::ranges::all_of(text, [](char character) {
        return std::isalnum(static_cast<unsigned char>(character)) || character == '_';
    });
}
} // namespace

void WatchQuest(std::string_view editorID)
{
    if (IsEditorID(editorID)) {
        watchedQuests.emplace(editorID);
    }
}

std::string QuestState()
{
    if (watchedQuests.empty()) {
        return "";
    }
    std::string members;
    for (const auto &editorID : watchedQuests) {
        const auto *quest = RE::TESForm::LookupByEditorID<RE::TESQuest>(editorID);
        const auto entry = quest ? std::format(
                                       "{{\"found\":true,\"running\":{},\"stage\":{}}}",
                                       quest->IsRunning(), quest->GetCurrentStageID())
                                 : std::string("{\"found\":false}");
        members += std::format("{}\"{}\":{}", members.empty() ? "" : ",", editorID, entry);
    }
    return std::format(",\"quests\":{{{}}}", members);
}
} // namespace bridge
