// The actor values that regeneration reads.
// See docs/skyrim/progression/actor-value-store.md#regeneration.

public import OpenSkyFormatsESM

nonisolated extension ActorValueIdentity {
    /// `CombatHealthRegenMult`.
    public static let combatHealthRegenIndex = index(named: "Combat Health Regen Multiply")
        ?? noneIndex

    private static let healthRate = index(named: "Heal Rate") ?? noneIndex
    private static let magickaRate = index(named: "Magicka Rate") ?? noneIndex
    private static let staminaRate = index(named: "Stamina Rate") ?? noneIndex
    private static let healthRateMult = index(named: "Heal Rate Mult") ?? noneIndex
    private static let magickaRateMult = index(named: "Magicka Rate Mult") ?? noneIndex
    private static let staminaRateMult = index(named: "Stamina Rate Mult") ?? noneIndex

    /// The value that holds the percentage of `kind` regained in one second.
    public static func rateIndex(of kind: ActorValueKind) -> Int32 {
        switch kind {
        case .health: healthRate
        case .magicka: magickaRate
        case .stamina: staminaRate
        }
    }

    /// The value that scales `kind`'s regeneration, 100 for its full speed.
    public static func rateMultIndex(of kind: ActorValueKind) -> Int32 {
        switch kind {
        case .health: healthRateMult
        case .magicka: magickaRateMult
        case .stamina: staminaRateMult
        }
    }
}
