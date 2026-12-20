// Which shouts the combat AI may list. See docs/skyrim/magic/shouts.md#an-npc-shout.

/// The combat AI lists a shout only while the voice recovery left is short.
nonisolated public enum CombatShoutChoice {
    /// `fCombatInventoryShoutMaxRecoveryTime`.
    public static let maxRecoverySeconds: Float = 5

    public static func allowsShouts(recoveryLeft: Float) -> Bool {
        recoveryLeft <= maxRecoverySeconds
    }
}
