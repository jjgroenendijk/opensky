import Foundation
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldInterface

/// What a guard does on seeing the player with a bounty.
nonisolated public enum CrimeResponse: Equatable, Sendable {
    /// Nothing: no bounty, or a faction that neither arrests nor attacks.
    case none
    /// Walk up and start the arrest conversation.
    case confront(bounty: Int32)
    /// Skip the conversation and fight.
    case attackOnSight(bounty: Int32)
}

/// The `CRVA` flags turned into a response for one bounty.
nonisolated public enum CrimeResponsePolicy: Sendable {
    /// `entry` is the faction's ledger row; nil owes nothing. A faction with no `CRVA`
    /// has arrest and attack on sight on.
    public static func response(
        _ entry: CrimeLedgerEntry?,
        values: Faction.CrimeValues?,
        settings: CrimeSettings = .vanilla
    ) -> CrimeResponse {
        guard let entry, entry.gold > 0 else { return .none }
        // CK wiki "Creating a Custom Crime Faction": without Arrest, guards "always try
        // to kill the player on sight if there is a bounty".
        let pastLine = (values?.attackOnSight ?? true)
            && settings.attacksOnSight(nonViolent: entry.nonViolentGold, violent: entry.violentGold)
        guard values?.arrest ?? true, !pastLine else { return .attackOnSight(bounty: entry.gold) }
        return .confront(bounty: entry.gold)
    }
}

/// The crime term of the hostility derivation, over a snapshot of the player's
/// ledger. A guard is hostile when its faction attacks on sight at this bounty or
/// seeks the arrest. A snapshot, because the derivation is nonisolated.
nonisolated public struct GuardCrimeHostility: CrimeHostilitySource, Equatable, Sendable {
    public let guardFaction: ReferenceKey?
    /// The ledger row per owed crime faction, which is all the term reads.
    public let bounties: [ReferenceKey: CrimeLedgerEntry]
    /// Each crime faction's `CRVA`.
    public let crimeValues: [ReferenceKey: Faction.CrimeValues]
    /// Crime factions that seek the arrest: their guards attack at once.
    public let seeksArrest: Set<ReferenceKey>
    public let settings: CrimeSettings
    /// Per witness, the criminals an alarm made it fight.
    public var alarmFighters: [ReferenceKey: Set<ReferenceKey>] = [:]

    public var criminals: Set<ReferenceKey> {
        alarmFighters.values.reduce(into: [.player]) { $0.formUnion($1) }
    }

    public func crimeReaction(
        of observer: ActorSocialProfile,
        toward target: ActorSocialProfile
    ) -> ActorReaction? {
        if alarmFighters[observer.key]?.contains(target.key) == true {
            return .enemy
        }
        guard
            target.key == .player,
            let faction = GuardRecognition.policedFaction(
                of: observer, guardFaction: guardFaction
            ),
            let bounty = bounties[faction], bounty.gold > 0
        else { return nil }
        if seeksArrest.contains(faction) {
            return .enemy
        }
        if
            case .attackOnSight = CrimeResponsePolicy.response(
                bounty, values: crimeValues[faction], settings: settings
            )
        {
            return .enemy
        }
        return nil
    }

    public init(
        guardFaction: ReferenceKey?,
        bounties: [ReferenceKey: CrimeLedgerEntry],
        crimeValues: [ReferenceKey: Faction.CrimeValues],
        seeksArrest: Set<ReferenceKey>,
        settings: CrimeSettings = .vanilla
    ) {
        self.guardFaction = guardFaction
        self.bounties = bounties
        self.crimeValues = crimeValues
        self.seeksArrest = seeksArrest
        self.settings = settings
    }
}
