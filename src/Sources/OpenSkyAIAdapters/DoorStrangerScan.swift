// The stranger an owner looks for before it locks its doors for the night
// (docs/skyrim/crime/bounty.md#owners-lock-and-unlock).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What an owner finds when it looks for a stranger.
enum DoorStrangerSearch: Equatable {
    case nobody
    /// A stranger may be there, but the detection check of one actor has not run yet.
    case notReady
    case found(ReferenceKey)
}

@MainActor
struct DoorStrangerScan {
    /// An actor counts as seen for this long after the owner lost sight of it.
    static let recentSeconds: Float = 5

    let game: any OwnerDoorLocksHost

    /// The first stranger `actor` sees in its interior `cell`, the player first. Nobody when
    /// the cell is public or its strangers were warned already.
    func search(for actor: ReferenceKey, cell: FormID, key: ReferenceKey) -> DoorStrangerSearch {
        guard !isPublic(cell, key: key), !isWarned(key) else { return .nobody }
        var result = DoorStrangerSearch.nobody
        // Only the actors that may not stay are asked about, because each question costs a
        // detection check.
        for target in candidates(in: .interior(cell))
            where target != actor && isStranger(target, to: actor, in: cell)
        {
            guard let seconds = secondsSinceSeen(target, by: actor) else {
                result = .notReady
                continue
            }
            if seconds < Self.recentSeconds {
                return .found(target)
            }
        }
        return result
    }

    /// The warned stranger is still alive in the owner's cell.
    func stays(_ stranger: ReferenceKey, in place: CellSceneLocation) -> Bool {
        candidates(in: place).contains(stranger)
            && game.worldState.component(ActorDeathState.self, for: stranger)?.isDead != true
    }

    func isWarned(_ key: ReferenceKey) -> Bool {
        flag(ScriptedStateName.warnedToLeave, of: key)
    }

    private func isPublic(_ cell: FormID, key: ReferenceKey) -> Bool {
        game.streamer.residentScene(at: .interior(cell))?.trespass.isPublicArea == true
            || flag(ScriptedStateName.publicCell, of: key)
    }

    private func candidates(in place: CellSceneLocation) -> [ReferenceKey] {
        let streamer = game.streamer
        let actors = streamer.residentReferenceIndex().sortedActorEntries.map(\.key)
            .filter { streamer.cellLocation(of: $0) == place }
        return (streamer.currentCellLocation == place ? [.player] : []) + actors
    }

    /// 0 while `actor` detects `target`. Nil while its check of another NPC has not run.
    private func secondsSinceSeen(_ target: ReferenceKey, by actor: ReferenceKey) -> Float? {
        guard let runtime = game.perception.runtime else { return .infinity }
        guard target == .player else {
            return runtime.secondsSinceDetected(target, by: actor)
        }
        let pair = runtime.state(observer: actor, target: target)
        return pair.isDetected ? 0 : pair.secondsSinceDetected
    }

    /// An ally or a friend would not be an enemy even if the owner were more aggressive.
    private func isStranger(
        _ target: ReferenceKey, to actor: ReferenceKey, in cell: FormID
    ) -> Bool {
        var intruder = CellLockListIntruder()
        intruder.isDown = isDown(target)
        intruder.isOwner = game.crime.isOwnerOrFriend(target, ofInterior: cell)
        intruder.isAllyOrFriend = game.factions.reaction(of: actor, toward: target)
            .map { $0 <= .friend } ?? false
        return CellLockListRule.pursues(intruder)
    }

    private func isDown(_ target: ReferenceKey) -> Bool {
        game.worldState.component(ActorDeathState.self, for: target)?.isDead == true
            || flag(ScriptedStateName.unconscious, of: target)
            || game.ragdoll.knockdowns.isKnockedDown(target)
    }

    private func flag(_ name: String, of key: ReferenceKey) -> Bool {
        game.scripts.bridge?.scriptedState(of: key).flag(name) == true
    }
}
