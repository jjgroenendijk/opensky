// What one observer makes of one target: the whole-number value of the last check, when
// and where the target was last noticed, and the state its stealth points leave for
// combat. See docs/skyrim/ai/detection.md#detection-state.

import Foundation
import simd

/// How aware one observer is of one target.
nonisolated public enum DetectionState: String, Equatable, Sendable, CaseIterable {
    /// A value below 0: nothing noticed.
    case unaware
    /// A sound event or a projectile was noticed, or the target was seen while its stealth
    /// points still last. There is a place to search.
    case suspicious
    /// The observer has the target.
    case detected
}

/// One observer's regard for one target, and the evidence behind it.
nonisolated public struct DetectionPairState: Equatable, Sendable {
    /// What combat acts on: for an aggressive observer the target's stealth points decide
    /// between suspicious and detected, for any other it is `noticed`.
    public var state: DetectionState = .unaware
    /// The detection value of the last check, with its terms.
    public var breakdown: DetectionBreakdown
    /// Distance at the last check, world units.
    public var distance: Float = 0
    /// Whether static collision left a sight line clear at the last check.
    public var hasLineOfSight = false
    /// The body point that sight line reached.
    public var sightPoint: ActorBodyPoint?
    /// Whether the target was inside the view cone at the last check.
    public var isInViewCone = false
    /// Where the target, or its sound, was when it was last noticed. A searching actor
    /// goes there. It is dropped `expireSeconds` after the last notice.
    public var lastKnownPosition: SIMD3<Float>?
    /// Simulated time since the last value above 0.
    public var secondsSinceDetected: Float = .infinity
    /// Simulated time since the last value of 0 or more.
    public var secondsSinceNoticed: Float = .infinity

    public static let unaware = DetectionPairState()

    /// A pair whose last check gave `value`, with nothing else known.
    public init(value: Float = DetectionBreakdown.uncheckedValue) {
        breakdown = DetectionBreakdown(soundFactor: 0, visualFactor: 0, value: value)
        state = noticed
    }

    /// What the last check's value alone says, without stealth points: above 0 the target
    /// is detected, and 0 is a sound event.
    public var noticed: DetectionState {
        if breakdown.isPerceiving {
            return .detected
        }
        return breakdown.value == 0 ? .suspicious : .unaware
    }

    /// Whether the last check gave a value above 0, which `GetDetected` answers with.
    public var isDetected: Bool {
        breakdown.isPerceiving
    }
}
