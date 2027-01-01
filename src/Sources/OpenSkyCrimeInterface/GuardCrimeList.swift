// The crimes a guard chases the player for. `ARRT` names the first one
// (docs/skyrim/crime/reports.md#the-crimes-a-guard-takes).

public import OpenSkyWorldState

/// The newest crime comes first. A load turns the order round, as the game does.
nonisolated public struct GuardCrimeList: WorldStateComponent, Sendable {
    public var crimes: [CrimeKind]

    public static var componentKind: WorldStateComponentKind {
        .guardCrimes
    }

    public init(crimes: [CrimeKind] = []) {
        self.crimes = crimes
    }
}

nonisolated extension WorldStateComponentKind {
    public static let guardCrimes = Self(
        rawValue: "guardCrimes", order: 75, affectsCellBuild: false
    )
}
