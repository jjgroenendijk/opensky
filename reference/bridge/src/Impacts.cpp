#include "Impacts.h"

#include <charconv>
#include <format>
#include <string>

namespace bridge {
namespace {
// What the last `impact` line reached: its words, its forms, and whether the game played it.
std::string lastImpact;

std::string_view NextWord(std::string_view &text)
{
    const auto start = text.find_first_not_of(' ');
    if (start == std::string_view::npos) {
        text = {};
        return {};
    }
    text.remove_prefix(start);
    const auto end = text.find(' ');
    const auto word = text.substr(0, end);
    text.remove_prefix(end == std::string_view::npos ? text.size() : end);
    return word;
}

bool ReadFloat(std::string_view &text, float &value)
{
    const auto word = NextWord(text);
    return std::from_chars(word.data(), word.data() + word.size(), value).ec == std::errc{};
}
} // namespace

void PlayImpact(std::string_view arguments, RE::TESObjectREFR *source)
{
    lastImpact = "{\"parsed\":false,\"found\":false,\"played\":false}";
    const auto hex = NextWord(arguments);
    RE::FormID id = 0;
    if (std::from_chars(hex.data(), hex.data() + hex.size(), id, 16).ec != std::errc{}) {
        return;
    }
    float x = 0, y = 0, z = 0, length = 0;
    if (!ReadFloat(arguments, x) || !ReadFloat(arguments, y) || !ReadFloat(arguments, z) ||
        !ReadFloat(arguments, length)) {
        return;
    }
    const auto start = arguments.find_first_not_of(' ');
    const std::string node(
        start == std::string_view::npos ? std::string_view{} : arguments.substr(start));
    lastImpact = "{\"parsed\":true,\"found\":false,\"played\":false}";
    auto *impacts = RE::TESForm::LookupByID<RE::BGSImpactDataSet>(id);
    auto *manager = RE::BGSImpactManager::GetSingleton();
    if (!impacts || !manager || !source) {
        return;
    }
    RE::NiPoint3 direction{x, y, z};
    const bool played =
        manager->PlayImpactEffect(source, impacts, node.c_str(), direction, length, false, false);
    lastImpact = std::format("{{\"parsed\":true,\"found\":true,\"played\":{}}}", played);
}

std::string ImpactState()
{
    return lastImpact.empty() ? "" : ",\"impact\":" + lastImpact;
}
} // namespace bridge
