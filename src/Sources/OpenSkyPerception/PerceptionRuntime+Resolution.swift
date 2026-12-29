import Foundation
import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import simd

extension PerceptionRuntime {
    /// This pass as a condition seam: every tracked pair plus every roster
    /// member's position. What the player detects joins it.
    public func resolution() -> DetectionResolution {
        var positions: [ReferenceKey: SIMD3<Float>] = [:]
        for observer in observers {
            positions[observer.key] = observer.feet
        }
        for target in targets {
            positions[target.key] = target.feet
        }
        return DetectionResolution(
            pairs: pairs.merging(playerPairs) { tracked, stored in
                tracked.breakdown.isPerceiving ? tracked : stored
            }, positions: positions
        )
    }
}
