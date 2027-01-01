// The crime seam of the condition context. See
// docs/skyrim/scripting/condition-functions-world.md#crime.

import OpenSkyConditions
public import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldState

/// What the crime seam was built from: the coordinator's own state, the store kinds
/// it reads, and where the player stands.
extension CrimeCoordinator {
    /// Only the player's ledger travels: nothing gives an NPC a bounty, so a
    /// whole table would be a per-frame walk for rows that are all empty.
    public func conditionResolution() -> CrimeConditionResolution {
        guard let reporter else { return .empty }
        return conditionCache.value(
            revisions: (conditionRevision, scriptedOwnerRevision?()), runtime: reporter.runtime,
            cell: world.currentCellLocation
        ) { CrimeConditionResolution(crime: self) }
    }
}

/// The seam, built from the coordinator's state. Only the player's ledger travels.
@MainActor
extension CrimeConditionResolution {
    init(crime: CrimeCoordinator) {
        guard let reporter = crime.reporter else {
            self = .empty
            return
        }
        let ledger = reporter.runtime.ledger()
        self.init(
            factions: reporter.runtime.factions,
            sourcePlugin: crime.pluginName,
            currentCrimeFaction: crime.crimeFaction(in: crime.world.currentCellLocation),
            ledgers: ledger.isEmpty ? [:] : [.player: ledger],
            situation: Self.situation(of: crime, ledger: ledger)
        )
        owners = { [weak crime] in crime?.crimeOwner(of: $0) }
    }

    private static func situation(
        of crime: CrimeCoordinator, ledger: CrimeLedgerState
    ) -> CrimeSituation {
        var alarmed = Set(crime.pursuitTargets.keys)
        var arresting: ReferenceKey?
        if case let .confront(guardKey, _, _) = crime.guards.active {
            alarmed.insert(guardKey)
            arresting = guardKey
        }
        let payable = ledger.entries.map(\.faction).filter { crime.canPayCrimeGold(to: $0) == true }
        var situation = CrimeSituation(
            guardFaction: crime.reporter?.runtime.factions.guardFactionKey,
            victims: crime.assaultedActors.union(crime.murders.keys),
            trespassers: crime.isPlayerTrespassing ? [.player] : [],
            alarmed: alarmed,
            arrestingGuard: arresting,
            payableFactions: Set(payable),
            lastSentenceDays: crime.lastSentenceDays
        )
        situation.trespassWarnings = crime.isPlayerTrespassing ? crime.ownerWarnings : [:]
        return situation
    }
}

/// The crime condition seam, built again only when something it reads changed.
final class CrimeConditionCache {
    private let cache = RevisionCache<CrimeConditionKey, CrimeConditionResolution>()

    /// The ledger, the gold that pays it, and faction memberships.
    private static let kinds: [WorldStateComponentKind] = [.crimeLedger, .inventory, .factions]

    /// `revisions` are the coordinator's own and the scripted owners'; `cell` is the
    /// player's.
    func value(
        revisions: (coordinator: UInt64, scriptedOwners: UInt64?), runtime: CrimeRuntime,
        cell: CellSceneLocation?,
        build: () -> CrimeConditionResolution
    ) -> CrimeConditionResolution {
        let key = CrimeConditionKey(
            coordinator: revisions.coordinator,
            store: runtime.revision(of: Self.kinds),
            scriptedOwners: revisions.scriptedOwners,
            cell: cell
        )
        return cache.value(for: key, build: build)
    }
}

struct CrimeConditionKey: Hashable {
    let coordinator: UInt64
    let store: UInt64
    let scriptedOwners: UInt64?
    let cell: CellSceneLocation?
}
