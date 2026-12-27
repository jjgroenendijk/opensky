// The fortify multiplier of the block formula: an enchantment value plus a potion value.
// Magnitudes are percentage points. Documented in docs/skyrim/magic/item-enchantments.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM

/// The fortify multiplier the block formula takes.
///
/// Pure arithmetic over a value reader, with no store and no world, so every
/// number below is a plain assertion in a test rather than something only a running
/// session can show.
nonisolated public enum CombatFortifyBonus: Sendable {
    /// Percentage points per unit of multiplier.
    public static let pointsPerWhole: Float = 100

    /// Block Modifier and Block Power Modifier.
    static let blockIndices = indices("Block Modifier", "Block Power Modifier")

    /// The multiplier a block earns, which multiplies the blocked fraction.
    static func block(reading value: (Int32) -> Float?) -> Float {
        multiplier(of: blockIndices, reading: value)
    }

    /// `1 + points / 100`, summing every index and floored at zero.
    ///
    /// Floored rather than allowed negative because the formulas it feeds treat
    /// their bonus as a non-negative multiplier: a detrimental effect big enough to
    /// take the sum below -100 points would otherwise turn a hit into a heal.
    public static func multiplier(of indices: [Int32], reading value: (Int32) -> Float?) -> Float {
        let points = indices.reduce(into: Float(0)) { total, index in
            guard let read = value(index), read.isFinite else { return }
            total += read
        }
        return max(0, 1 + points / pointsPerWhole)
    }

    /// The vanilla indices `names` spell, dropping any the table does not name so
    /// a renamed value is a missing term rather than a crash.
    private static func indices(_ names: String...) -> [Int32] {
        names.compactMap { ActorValueIdentity.index(named: $0) }
    }
}
