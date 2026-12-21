// A synced actor in a pair refuses every action it asks for, drawing and sheathing included.
// See docs/skyrim/animation/paired-animations.md#synced-movement.

import Foundation

nonisolated public enum SyncedActionRefusal {
    /// The graph bool that the kill move machines drive while a half plays.
    public static let syncedVariable = "bIsSynced"
    /// The graph events of the draw and sheathe actions.
    public static let drawAndSheatheEvents = [
        "weaponDraw", "weaponSheathe", "WeapEquip", "Magic_Equip", "Unequip"
    ]

    public static func refuses(_ event: String, isSynced: Bool, inPair: Bool) -> Bool {
        guard isSynced, inPair else { return false }
        return drawAndSheatheEvents.contains { event.caseInsensitiveCompare($0) == .orderedSame }
    }
}
