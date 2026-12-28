// Which crime faction a theft is charged to, from its victim and the witnesses that detect
// the thief. See docs/skyrim/crime/theft.md#the-faction-that-is-charged.

public import OpenSkyFormatsESM

/// The victim or one witness of a theft.
nonisolated public struct TheftParty: Equatable, Sendable {
    public let key: ReferenceKey
    public var crimeFaction: ReferenceKey?
    public var isGuard = false
    /// The factions in the `CRGR` list of its crime faction.
    public var sharedCrimeFactions: Set<ReferenceKey> = []
    /// The steal multiplier of its crime faction is above 0.
    public var chargesThefts = true
    /// The crime faction of the owner on its own placed reference.
    public var ownersCrimeFaction: ReferenceKey?

    public init(key: ReferenceKey, crimeFaction: ReferenceKey? = nil) {
        self.key = key
        self.crimeFaction = crimeFaction
    }

    func cares(about faction: ReferenceKey) -> Bool {
        crimeFaction == faction || sharedCrimeFactions.contains(faction)
    }
}

nonisolated public struct TheftCharge: Equatable, Sendable {
    public var faction: ReferenceKey?
    /// The victim, or a witness that cares, detects the thief.
    public var isDetected = false

    /// `witnesses` detect the thief, in the order the game asks them.
    public init(victim: TheftParty?, witnesses: [TheftParty]) {
        guard let victim else { return }
        let victimDetects = witnesses.contains { $0.key == victim.key }
        guard var faction = victim.crimeFaction else {
            guard victimDetects else { return }
            isDetected = true
            faction = victim.ownersCrimeFaction
            return
        }
        isDetected = victimDetects
        var guardCame = false
        for witness in witnesses where witness.chargesThefts && witness.cares(about: faction) {
            guard let own = witness.crimeFaction else { continue }
            isDetected = true
            guard own != faction else { continue }
            if witness.isGuard {
                guardCame = true
                faction = own
            } else if !guardCame {
                faction = own
                break
            }
        }
        self.faction = faction
    }
}
