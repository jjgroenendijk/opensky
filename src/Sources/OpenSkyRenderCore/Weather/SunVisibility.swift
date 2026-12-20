// How much of the sun the world leaves open, which sizes and hides its glare
// (docs/skyrim/sky/celestial-sky.md#sizes). Pure: the measured hidden share and the time go in.

import simd

nonisolated public struct SunVisibility: Equatable, Sendable {
    /// Visibility the value moves per second.
    public static let rate: Float = 4

    /// 0 to 1; it scales the glare card.
    public private(set) var value: Float = 0

    public init(value: Float = 0) {
        self.value = simd_clamp(value, 0, 1)
    }

    /// `hidden` is the share of the sun's test card that geometry covers, 1 when none of it
    /// is on screen. Below `minimum` the target counts as hidden.
    public mutating func advance(hidden: Float, minimum: Float, seconds: Float) {
        guard seconds.isFinite, seconds > 0, hidden.isFinite else { return }
        let open = 1 - simd_clamp(hidden, 0, 1)
        let target = open * open
        let step = Self.rate * seconds
        if hidden >= 1 || target < minimum {
            // A fall that would pass the minimum hides the glare and starts again from 0.
            let fallen = value - step
            value = fallen < minimum ? 0 : fallen
        } else if value < target {
            value = min(value + step, target)
        } else {
            value = target
        }
    }

    /// The glare shows only from the minimum up.
    public func showsGlare(minimum: Float) -> Bool {
        value >= minimum && value > 0
    }
}
