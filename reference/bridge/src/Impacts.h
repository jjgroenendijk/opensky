// Plays an impact data set as Papyrus `PlayImpactEffect` does, which the console cannot run,
// so a check can leave the same decal in both games.
#pragma once

#include <string>
#include <string_view>

namespace bridge {
/// `impact <IPDS FormID> <dx> <dy> <dz> <length> [node]`: picks from `source`, or from its
/// named node, along the world direction, and plays the set where the pick meets a surface.
void PlayImpact(std::string_view arguments, RE::TESObjectREFR *source);

/// The `impact` member of the state: what the last `impact` line did, or nothing.
std::string ImpactState();
} // namespace bridge
