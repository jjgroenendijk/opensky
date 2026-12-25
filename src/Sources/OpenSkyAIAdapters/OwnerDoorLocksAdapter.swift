// The doors an NPC locks and unlocks as their owner, and the stranger it warns before it
// locks them. See docs/skyrim/crime/bounty.md#owners-lock-and-unlock.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `OwnerDoorLocksAdapter` reads from the session.
@MainActor
public protocol OwnerDoorLocksHost: AnyObject, SendableMetatype {
    var crime: any CrimePort { get }
    var factions: any FactionPort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct OwnerDoorLocksAdapter {
    let game: any OwnerDoorLocksHost
    let packageMoves: AIPackageMovesAdapter
    let warned: WarnedStrangers

    /// How far an owner unlocks its doors when a package flag asks it to.
    static let ownerDoorReach: Float = 5000
    /// How often an owner looks whether the stranger it warned is gone.
    static let leaveCheckSeconds: Float = 1

    /// The procedures reach every door of the interior the owner stands in at the place,
    /// and none outdoors. An owner that `warns` and sees a stranger there warns it once, and
    /// keeps the doors unlocked until it is gone.
    func setDoorsLocked(
        _ locked: Bool, warns: Bool, owner actor: ReferenceKey
    ) -> PackageActionResult {
        guard let bridge = game.scripts.bridge, isAlive(actor) else { return .failed }
        guard
            let place = game.streamer.cellLocation(of: actor), case let .interior(cell) = place
        else { return .done }
        let doors = entries().filter { game.streamer.cellLocation(of: $0.key) == place }
        let key = locked ? bridge.referenceKey(forFormID: cell) : nil
        if warns, let key, let isNew = waitsForStranger(actor, cell: cell, key: key) {
            if isNew {
                setLocked(false, doors: doors, owner: actor)
            }
            return .retry(afterSeconds: Self.leaveCheckSeconds)
        }
        setLocked(locked, doors: doors, owner: actor)
        if let key {
            mark(key, isWarned: false)
        }
        return .done
    }

    /// Nil when no stranger is there, true when the owner warns one now, and false while the
    /// one it warned stays or while a detection check has not run.
    private func waitsForStranger(
        _ actor: ReferenceKey, cell: FormID, key: ReferenceKey
    ) -> Bool? {
        if let known = warned.stranger(of: actor, in: key), scan.stays(known, in: .interior(cell)) {
            return false
        }
        warned.forget(actor)
        // A mark that no owner stands behind, as after a load, warns again.
        if !warned.hasOwner(in: key) {
            mark(key, isWarned: false)
        }
        switch scan.search(for: actor, cell: cell, key: key) {
        case .nobody: return nil
        case .notReady: return false
        case let .found(stranger):
            mark(key, isWarned: true)
            warned.note(stranger, owner: actor, cell: key)
            _ = game.storyWorld.sayTopic("TRES", speaker: actor, lookAt: stranger)
            return true
        }
    }

    /// The package door flags reach the owner's doors within 5000 units: in an interior
    /// only its own cell, outdoors every loaded cell.
    func unlockOwnedDoors(of actor: ReferenceKey) -> PackageActionResult {
        guard
            isAlive(actor),
            let place = game.streamer.cellLocation(of: actor),
            let center = packageMoves.packageActorPosition(actor)
        else { return .failed }
        var doors = entries().filter { entry in
            entry.placedReference.map {
                simd_distance($0.placement.position, center) <= Self.ownerDoorReach
            } == true
        }
        if case .interior = place {
            doors = doors.filter { game.streamer.cellLocation(of: $0.key) == place }
        }
        setLocked(false, doors: doors, owner: actor)
        return .done
    }

    /// The cell the actor stands in, when the actor is its owner.
    func ownedCell(of actor: ReferenceKey) -> CellSceneLocation? {
        game.crime.ownedCell(of: actor)
    }

    func isLoaded(_ cell: CellSceneLocation) -> Bool {
        game.streamer.residentCellLocations.contains(cell)
    }

    private var scan: DoorStrangerScan {
        DoorStrangerScan(game: game)
    }

    private func entries() -> [RuntimeReferenceEntry] {
        game.streamer.residentReferenceIndex().sortedEntries()
    }

    private func isAlive(_ actor: ReferenceKey) -> Bool {
        game.worldState.component(ActorDeathState.self, for: actor)?.isDead != true
    }

    /// The cell's "warned to leave" state, so the next try locks the doors.
    private func mark(_ cell: ReferenceKey, isWarned: Bool) {
        guard scan.isWarned(cell) != isWarned else { return }
        game.scripts.bridge?.updateScriptedState(of: cell) {
            $0.setFlag(ScriptedStateName.warnedToLeave, isWarned ? true : nil)
        }
    }
}

/// The stranger each owner warned and waits for. Not saved: after a load it warns again.
final class WarnedStrangers {
    private var byOwner: [ReferenceKey: (stranger: ReferenceKey, cell: ReferenceKey)] = [:]

    func stranger(of owner: ReferenceKey, in cell: ReferenceKey) -> ReferenceKey? {
        byOwner[owner].flatMap { $0.cell == cell ? $0.stranger : nil }
    }

    func hasOwner(in cell: ReferenceKey) -> Bool {
        byOwner.values.contains { $0.cell == cell }
    }

    func note(_ stranger: ReferenceKey, owner: ReferenceKey, cell: ReferenceKey) {
        byOwner[owner] = (stranger, cell)
    }

    func forget(_ owner: ReferenceKey) {
        byOwner[owner] = nil
    }
}

extension OwnerDoorLocksAdapter {
    /// Locks or unlocks each door the actor owns that has lock data, and the door
    /// behind a load door with it.
    private func setLocked(
        _ locked: Bool, doors: [RuntimeReferenceEntry], owner actor: ReferenceKey
    ) {
        guard let bridge = game.scripts.bridge else { return }
        let base = game.streamer.referenceEntry(key: actor)?.placedActor?.base
        for entry in doors {
            guard let owned = ownedDoor(entry, actor: actor, base: base) else { continue }
            if writeLock(locked, keys: owned.keys), owned.isLoadDoor {
                bridge.gameNatives.ownerLocks.append(
                    PapyrusOwnerLock(reference: entry.key, isLocked: locked)
                )
            }
        }
    }

    /// The door and the door behind it when the actor owns them, and whether it is a load
    /// door. A door without an owner takes the linked door's; the rank is always its own.
    private func ownedDoor(
        _ entry: RuntimeReferenceEntry, actor: ReferenceKey, base: FormID?
    ) -> (keys: [ReferenceKey], isLoadDoor: Bool)? {
        guard let door = entry.placedReference, isDoor(entry) else { return nil }
        let isLoadDoor = door.teleportDestination != nil
        let partner = door.teleportDestination.flatMap {
            game.streamer.referenceEntry(formID: $0.door)
        }
        guard
            let owner = door.owner ?? partner?.placedReference?.owner,
            owner == base || (isLoadDoor && holdsRank(
                door.ownerFactionRank, in: owner, actor: actor
            ))
        else { return nil }
        return ([entry.key, partner?.key].compactMap(\.self), isLoadDoor)
    }

    private func isDoor(_ entry: RuntimeReferenceEntry) -> Bool {
        entry.placedReference?.teleportDestination != nil
            || game.streamer.residentInteraction(reference: entry.formID)?.action == .open
    }

    /// Any member may when the door asks for no rank. A rank below 0 is none.
    private func holdsRank(_ asked: Int32?, in owner: FormID, actor: ReferenceKey) -> Bool {
        guard
            let bridge = game.scripts.bridge,
            let faction = bridge.referenceKey(forFormID: owner),
            case let held?? = bridge.factionRank(of: actor, in: faction)
        else { return false }
        return held >= 0 && Int32(held) >= asked ?? 0
    }

    /// Writes the lock state of each key that has lock data; true when one had.
    private func writeLock(_ locked: Bool, keys: [ReferenceKey]) -> Bool {
        guard let bridge = game.scripts.bridge else { return false }
        var changed = false
        for key in keys {
            guard var state = bridge.lockState(for: key) else { continue }
            changed = true
            if state.isLocked != locked {
                state.isLocked = locked
                _ = bridge.write(state.erased, for: key)
            }
        }
        return changed
    }
}
