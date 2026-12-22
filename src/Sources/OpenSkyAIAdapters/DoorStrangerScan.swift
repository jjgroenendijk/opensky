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

@MainActor
struct DoorStrangerScan {
    /// An actor counts as seen for this long after the owner lost sight of it.
    static let recentSeconds: Float = 5

    let game: any OwnerDoorLocksHost

    /// The first stranger `actor` sees in its interior `cell`, the player first. Nil when
    /// the cell is public or its strangers were warned already.
    func stranger(for actor: ReferenceKey, cell: FormID, key: ReferenceKey) -> ReferenceKey? {
        guard !isPublic(cell, key: key), !isWarned(key) else { return nil }
        return candidates(in: .interior(cell)).first {
            $0 != actor && isSeen($0, by: actor) && isStranger($0, to: actor, in: cell)
        }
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

    private func isSeen(_ target: ReferenceKey, by actor: ReferenceKey) -> Bool {
        guard let pair = game.perception.runtime?.state(observer: actor, target: target) else {
            return false
        }
        return pair.isDetected || pair.secondsSinceDetected < Self.recentSeconds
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
