// Sneak trains while a crouched target stays hidden near an observer. UESP
// "Skyrim:Leveling". See docs/skyrim/ai/detection.md.

public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics

extension PerceptionRuntime {
    /// Crouched targets that an observer within `skillUseRange` tracks and that
    /// no observer detects, in roster order. Outside combat, an observer kept off the
    /// stealth meter counts for nothing toward the player.
    public func hiddenSneakers() -> [ReferenceKey] {
        let range = settings.skillUseRange.value
        return targets.filter(\.isSneaking).filter { target in
            let judgesAll = target.key != .player || target.isInCombat
            let watched = pairs.filter {
                $0.key.target == target.key
                    && (judgesAll || observerIndex[$0.key.observer]?.isOffStealthMeter != true)
            }
            return watched.contains { $0.value.distance <= range }
                && !watched.contains { $0.value.state == .detected }
        }.map(\.key)
    }
}
