import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `FollowerCommandTasksAdapter` reads from the session.
@MainActor
public protocol FollowerCommandTasksHost: AnyObject, SendableMetatype {
    var aiWorld: any AIWorldPort { get }
    var crime: any CrimePort { get }
    var furniture: any FurniturePort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var magic: any MagicPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `FollowerCommandWorldAdapter`, over its own narrow host.
public struct FollowerCommandTasksAdapter {
    public let game: any FollowerCommandTasksHost
}

extension FollowerCommandTasksAdapter {
    /// What the rules know about `key`, or nil when it is nothing a follower can use.
    public func commandTarget(_ key: ReferenceKey) -> FollowerCommandTarget? {
        guard let entry = game.streamer.referenceEntry(key: key) else { return nil }
        var target: FollowerCommandTarget
        if entry.placedActor != nil {
            guard let position = game.aiWorld.packageActorPosition(key) else { return nil }
            let dead = game.aiWorld.packageActorActivity(key) == .dead
            target = FollowerCommandTarget(
                key: key, kind: dead ? .corpse : .actor, position: position
            )
            target.isHostile = game.scripts.bridge?.isHostile(key, toward: .player) == true
        } else {
            guard
                let interaction = game.streamer.residents
                    .residentInteraction(reference: entry.formID)
            else { return nil }
            target = FollowerCommandTarget(
                key: key, kind: Self.kind(of: interaction),
                position: interaction.position
            )
            let locks = game.inventory.locks
            if let lock = locks.lock(of: interaction), lock.state.isLocked {
                target.lock = locks.difficulty(of: lock.shown)
            }
            target.isOwned = game.crime.reporter?.verdict(on: key).isTheft == true
            target.isBed = interaction.seats.contains {
                $0.animationType == FurnitureSeat.sleepAnimation
            }
        }
        target.noFavorAllowed = game.scripts.bridge?.scriptedState(of: key)
            .flag(Self.noFavorAllowed) == true
        return target
    }

    public func followerMayUse(_ furniture: ReferenceKey, follower: ReferenceKey) -> Bool {
        guard let seats = game.aiWorld.furnitureSeats(of: furniture) else { return false }
        let hasKeyword = { game.aiWorld.furnitureActorHasKeyword(follower, $0) }
        if let keyword = seats.first?.rules.useKeyword, !hasKeyword(keyword) {
            return false
        }
        return seats.indices.contains { index in
            seats[index].isEnabled && seats[index].keyword.map(hasKeyword) ?? true
                && !game.furniture.isInUse(furniture, marker: index, ignoringReserved: false)
        }
    }

    public func performFollowerTask(_ task: FollowerCommandTask, follower: ReferenceKey) -> Bool {
        guard let key = task.target.key else { return false }
        if task.unlocks, !unlock(key, isCrime: task.crime != nil) {
            return false
        }
        switch task.action {
        case .activate where task.target.kind == .furniture:
            if case .success = game.furniture.use(key, by: follower) {
                return true
            }
            return false
        case .activate:
            return game.aiWorld.activate(key, by: follower) == .done
        case .moveTo:
            return true
        case .pickUp:
            return game.inventory.followerTakes.followerPickUp(key, by: follower)
        case .loot:
            return game.inventoryWorld.run(game.inventory.followerTakes.followerTakeAll(
                from: key,
                by: follower
            ))
        case .attack:
            if task.crime == .violence {
                game.crime.reportAssault(on: key, wasHostile: false, aggressor: follower)
            }
            return game.scripts.bridge?.startActorCombat(follower, target: key) == true
        }
    }

    /// The follower opens the lock without lockpicks. Picking an owner's lock is
    /// the player's crime.
    private func unlock(_ key: ReferenceKey, isCrime: Bool) -> Bool {
        guard
            let formID = game.streamer.referenceEntry(key: key)?.formID,
            let interaction = game.streamer.residents.residentInteraction(reference: formID)
        else { return false }
        _ = game.inventoryWorld.run(game.inventory.locks.setLocked(interaction, locked: false))
        if isCrime {
            _ = game.crime.reportLockpicking(of: key)
        }
        return true
    }
}

extension FollowerCommandTasksAdapter {
    public static let noFavorAllowed = "noFavorAllowed"

    public static func kind(of interaction: PlacedInteraction) -> FollowerCommandTarget.Kind {
        switch interaction.action {
        case .take: .item
        case .open: .door
        case .search: .container
        case .talk: .actor
        case .activate, .use, .harvest: interaction.seats.isEmpty ? .activator : .furniture
        }
    }
}
