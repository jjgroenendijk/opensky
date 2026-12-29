// Who takes the player's yield, and what the rest of the session does with one
// (docs/skyrim/combat/groups.md#yielding).

import OpenSkyActorsInterface
public import OpenSkyCombat
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldState

/// What `CombatPeaceAdapter` reads from the session.
@MainActor
public protocol CombatPeaceHost: AnyObject, SendableMetatype {
    var crime: any CrimePort { get }
    var factions: any FactionPort { get }
    var packages: any PackagePort { get }
    var storyManager: any StoryManagerPort { get }
    var storyWorld: any StoryWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatPeaceAdapter: CombatPeaceWorld {
    private static let acceptSubtype = "ACYI"

    let game: any CombatPeaceHost

    public var mayYield: Bool {
        game.crime.jailStay == nil && !game.crime.hasEscapedJail
    }

    public func surrender(to guards: [ReferenceKey]) -> Bool {
        guard game.crime.surrender(to: guards) else { return false }
        for key in guards {
            game.factions.forgetAnger(of: key)
        }
        return true
    }

    public func resumeResistance() {
        game.crime.resumeResistance()
    }

    public func refusesPeace(_ key: ReferenceKey) -> Bool {
        if isAngry(key), !game.crime.isRecentVictim(key) {
            return true
        }
        if game.crime.isGuard(key), game.crime.attacksPlayerOnSightForCrimes(key) {
            return true
        }
        return isMarked(.player) && game.factions.reaction(of: key, toward: .player) == .enemy
    }

    private func isAngry(_ key: ReferenceKey) -> Bool {
        game.crime.isAngry(key)
            || game.worldState.delta(for: key)?.component(ActorCombatState.self)?
            .hostility == .hostile
    }

    private func isMarked(_ key: ReferenceKey) -> Bool {
        game.worldState.delta(for: key)?.component(ScriptedReferenceState.self)?
            .flag(ScriptedStateName.attackedOnSight) == true
    }

    public func isBitter(
        _ key: ReferenceKey, toward other: ReferenceKey, foughtByOther: Bool
    ) -> Bool {
        let reaction = game.factions.reaction(of: key, toward: other)
        if foughtByOther {
            return reaction != .ally && reaction != .friend
        }
        return isMarked(other) && reaction == .enemy
    }

    public func forgiveCrimes(against members: [ReferenceKey]) {
        for key in members where game.crime.isRecentVictim(key) {
            game.factions.forgetAnger(of: key)
        }
        game.crime.forgiveCrimes(against: members)
    }

    public func calmBystanders() {
        game.packages.endFlights(from: .player)
        game.storyManager.social.endWatches()
    }

    public func sayPeace(_ key: ReferenceKey) {
        game.storyWorld.sayTopic(FourCC(code: Self.acceptSubtype), speaker: key, lookAt: .player)
    }
}
