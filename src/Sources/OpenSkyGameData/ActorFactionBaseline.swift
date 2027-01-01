// The factions an actor is authored into (NPC_ `SNAM`) and its AI attributes
// (`AIDT`), through the template chain. Record-side; `FactionRuntime` is the store
// side. One `resolveFactions(base:)` walk answers both, as hostility needs both.
// See docs/skyrim/ai/hostility.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// What plugin data authors about one actor's social standing.
nonisolated public struct ActorFactionBaseline: Equatable, Sendable {
    public let memberships: [ActorBase.FactionMembership]
    public let aiData: ActorAIData
    /// The authored `CRIF`, as a raw link in the resolver's plugin. Nil for an actor
    /// that reports crimes to nobody.
    public var crimeFaction: FormID?
    /// The base record has the Unique flag. A base from a leveled list is never Unique.
    public var isUnique = false

    /// An actor no record describes: the player, and any generated actor.
    public static let none = ActorFactionBaseline(memberships: [], aiData: .absent)
}

/// Re-derives actor faction lists and AI attributes from plugin data.
nonisolated public struct ActorFactionBaselineResolver: Sendable {
    /// Template-chain resolution, which supplies both field groups.
    public private(set) var templates: ActorTemplateResolver

    /// This resolver for one placed reference's roll.
    public func rolling(_ roll: LeveledRoll?) -> Self {
        var copy = self
        copy.templates = templates.rolling(roll)
        return copy
    }

    init(templates: ActorTemplateResolver) {
        self.templates = templates
    }

    /// Built from the indexes the actor-value side already loaded, rather than
    /// walking the plugin a second time for records that are already in memory.
    public init(actorValues: ActorValueResolver) {
        templates = actorValues.templates
    }

    /// What plugin data authors for `base`. A broken template chain resolves to
    /// `ActorFactionBaseline.none`: no factions and no fights, the safe failure.
    public func baseline(for base: FormID) -> ActorFactionBaseline {
        guard let resolved = attempt({ try templates.resolveFactions(base: base) })
        else { return .none }
        return ActorFactionBaseline(
            memberships: resolved.factions.value,
            aiData: resolved.aiData.value ?? .absent,
            crimeFaction: resolved.crimeFaction,
            isUnique: resolved.isUnique
        )
    }

    /// The baseline for one actor-value subject, which is what a runtime
    /// holding an `ActorValueHolder` actually has in hand.
    ///
    /// The player reads the `Player` actor record, whose factions include `PlayerFaction`.
    func baseline(for subject: ActorValueSubject) -> ActorFactionBaseline {
        switch subject {
        case let .actor(base): baseline(for: base)
        case .player: baseline(for: MenuRecordData.playerBase)
        case .generated: .none
        }
    }
}
