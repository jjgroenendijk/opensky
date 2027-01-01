// Which crime faction a theft or an assault is charged to, from its victim and the witnesses
// that detect the criminal. See docs/skyrim/crime/theft.md#the-faction-that-is-charged and
// docs/skyrim/crime/script-alarms.md#actorsendassaultalarm.

public import OpenSkyFormatsESM

/// The victim or one witness of a crime.
nonisolated public struct CrimeParty: Equatable, Sendable {
    public let key: ReferenceKey
    public var crimeFaction: ReferenceKey?
    public var isGuard = false
    /// The factions in the `CRGR` list of its crime faction.
    public var sharedCrimeFactions: Set<ReferenceKey> = []
    /// Its crime faction has a price for this kind of crime.
    public var charges = true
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

nonisolated public struct CrimeCharge: Equatable, Sendable {
    public var faction: ReferenceKey?
    /// The victim, or a witness that cares, detects the criminal.
    public var isDetected = false

    /// `witnesses` detect the criminal, in the order the game asks them.
    public init(victim: CrimeParty?, witnesses: [CrimeParty]) {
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
        for witness in witnesses where witness.cares(about: faction) {
            isDetected = true
            guard witness.charges, let own = witness.crimeFaction, own != faction
            else { continue }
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
