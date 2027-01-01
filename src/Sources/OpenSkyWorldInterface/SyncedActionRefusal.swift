// A synced actor in a pair refuses every new action it asks for.
// See docs/skyrim/animation/paired-animations.md#synced-movement.

import Foundation

nonisolated public enum SyncedActionRefusal {
    /// The graph bool that the kill move machines drive while a half plays.
    public static let syncedVariable = "bIsSynced"
    /// The graph events of the draw and sheathe actions.
    public static let drawAndSheatheEvents = [
        "WeapEquip", "Magic_Equip", "Unequip", "weapUnequip", "equip", "combatStanceStart",
        "combatStanceStop"
    ]
    /// How the graph events of the attack, bash, and block actions start, for either hand.
    static let actionPrefixes = [
        "attackStart", "attackPowerStart", "bowAttackStart", "bashStart", "bashPowerStart",
        "blockStart"
    ]

    public static func refuses(_ event: String, isSynced: Bool, inPair: Bool) -> Bool {
        guard isSynced, inPair else { return false }
        let event = event.lowercased()
        return drawAndSheatheEvents.contains { event == $0.lowercased() }
            || actionPrefixes.contains { event.hasPrefix($0.lowercased()) }
    }
}
