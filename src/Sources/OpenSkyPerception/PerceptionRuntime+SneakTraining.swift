// The sneak eye's target, and the Sneak training of the player.
// See docs/skyrim/ai/detection.md#sneak-training.

import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics

extension PerceptionRuntime {
    /// The skill uses that becoming hidden in combat gives.
    static let becomingHiddenUses: Float = 2.5

    private var sneakingPlayer: PerceptionTarget? {
        targetIndex[.player].flatMap { $0.isSneaking ? $0 : nil }
    }

    /// The pairs of the actors that count for the eye.
    private var countedPairs: [DetectionPairState] {
        pairs.filter {
            $0.key.target == .player
                && observerIndex[$0.key.observer]?.isOffStealthMeter == false
        }.map(\.value)
    }

    /// Where the eye goes, or nil while the player does not sneak.
    var sneakEyeTarget: Int? {
        guard let player = sneakingPlayer else { return nil }
        guard player.isInCombat else {
            return countedPairs.contains { $0.breakdown.value > 0 } ? SneakEye.open : 0
        }
        let points = groups.records.filter { $0.target == .player }
            .compactMap { pools[$0]?.points }.min() ?? Float(SneakEye.open)
        return max(0, SneakEye.open - Int(points))
    }

    /// Whether this moment trains Sneak: the player is nearly found. In combat standing still
    /// counts too.
    var trainsSneak: Bool {
        guard let player = sneakingPlayer else { return false }
        guard !player.isInCombat else {
            return (1 ..< SneakEye.open).contains(sneakEyeTarget ?? 0)
        }
        guard player.gait != nil else { return false }
        let counted = countedPairs
        guard let best = counted.map(\.breakdown.value).max() else { return false }
        return best < 0 && best > DetectionBreakdown.uncheckedValue
            && counted.contains { $0.hasLineOfSight && $0.isInViewCone }
    }

    /// Moves the eye by one frame, of which `seconds` were simulated.
    /// - Returns: the Sneak skill uses the player earned.
    func advanceSneakEye(seconds: Float) -> Float {
        let arrival = sneakEye.advance(toward: sneakEyeTarget)
        let hid = arrival == .hidden && targetIndex[.player]?.isInCombat == true
        return (trainsSneak ? settings.skillUsePerSecond.value * seconds : 0)
            + (hid ? Self.becomingHiddenUses : 0)
    }
}
