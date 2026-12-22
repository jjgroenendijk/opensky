// The tempering formulas: the quality a skill reaches and the bonus a quality gives.
// A level is a tenth of an item's condition over the plain 1.0, so level 1 is 1.1.
// See docs/skyrim/items/crafting.md.

import Foundation

nonisolated public enum Tempering {
    /// UESP names for levels 1 to 6. Higher levels exist past Legendary.
    public static let names = ["Fine", "Superior", "Exquisite", "Flawless", "Epic", "Legendary"]

    /// The best condition is `1.1 + 0.005 * (1 + 0.5825 * (skill - 15))`, rounded to a
    /// tenth. `perk` is 1 with the matching smithing perk, which doubles the part above 1.1.
    public static func maximumLevel(smithing: Float, perk: Float = 0) -> Int32 {
        guard smithing.isFinite, perk.isFinite else { return 0 }
        // Counted in tenths over 1.1, so level 1 is zero.
        let gain = 0.05 * (1 + 0.5825 * (smithing - 15))
        let scaled = gain > 0 ? gain * max(0, 1 + perk) : gain
        return Int32(clamping: Int(max(0, 1 + min(scaled, 1_000_000)).rounded()))
    }

    /// `(3.6 * level - 1.6) * factor`. The factor is 1 for body armor and 0.5 for
    /// everything else, weapons included.
    public static func bonus(level: Int32, isBodyArmor: Bool) -> Float {
        guard level > 0 else { return 0 }
        // Tenths, so whole levels give exact sums: 3.6 - 1.6 in Float is 2.0000002.
        return (36 * Float(level) - 16) / 10 * (isBodyArmor ? 1 : 0.5)
    }

    /// The UESP value multiplier: Fine is 1.167, Legendary 2.0.
    public static func valueMultiplier(level: Int32) -> Float {
        1 + Float(max(0, level)) / 6
    }

    /// The level of a condition a record gives, such as `XHLP`. At 1 or below it is plain.
    public static func level(condition: Float) -> Int32 {
        guard condition.isFinite, condition > 1 else { return 0 }
        return Int32(clamping: Int(min((condition - 1) * 10, 1_000_000).rounded()))
    }

    static func name(level: Int32) -> String {
        guard level > 0 else { return "plain" }
        let index = Int(level) - 1
        return index < names.count ? names[index] : "Legendary +\(index - names.count + 1)"
    }
}
