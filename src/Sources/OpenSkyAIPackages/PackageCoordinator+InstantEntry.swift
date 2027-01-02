// The pass that puts arriving actors straight into their furniture
// (docs/skyrim/world/furniture-instant-entry.md).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Which arriving actors get the pass.
struct PackageInstantEntries {
    private var playerSpace: SceneSpace?
    /// The player is in a new space, and its actors have not come yet.
    private var awaitsNewSpace = false
    var actors: Set<ReferenceKey> = []
    /// A save or a new game replaced the session, and its actors have not come yet.
    private(set) var awaitsSession = false
    /// Not every cell of a replaced session has come yet.
    private var awaitsCells = false
    /// The mount of each rider of a loaded save whose model has not come yet.
    var waitingRides: [ReferenceKey: ReferenceKey] = [:]
    private var isSavedGame = false
    /// Actors a save says are on foot, so the pass does not put them in the saddle.
    private var onFoot: Set<ReferenceKey> = []
    private var wasCovered = false

    mutating func awaitSession() {
        self = PackageInstantEntries()
        awaitsSession = true
        awaitsCells = true
    }

    /// After `awaitSession()`.
    mutating func resume(_ rides: [ReferenceKey: ReferenceKey]) {
        waitingRides = rides
        isSavedGame = true
    }

    func mountsAtOnce(_ actor: ReferenceKey) -> Bool {
        actors.contains(actor) && !onFoot.contains(actor)
    }

    mutating func finish(_ actor: ReferenceKey) {
        actors.remove(actor)
        onFoot.remove(actor)
    }

    /// False while a loading screen covers a replaced session: an actor whose cell is still
    /// to come would count as unloaded, and walk off from its place in the save. A cover that
    /// lifts over an empty place ends the wait for its actors too.
    mutating func hasEveryCell(isCovered: Bool) -> Bool {
        if wasCovered, !isCovered {
            awaitsSession = false
        }
        wasCovered = isCovered
        awaitsCells = awaitsCells && isCovered
        return !awaitsCells
    }

    /// The actors of the player's own cell get the pass only behind a loading screen.
    @MainActor
    mutating func note(_ arrived: [ReferenceKey], world: any PackageWorld) {
        let space = world.packageActorSpace(.player)
        if space != playerSpace {
            playerSpace = space
            awaitsNewSpace = space != nil
        }
        guard !arrived.isEmpty else { return }
        if isSavedGame, awaitsCells {
            onFoot.formUnion(arrived)
        }
        let isBehindScreen = awaitsNewSpace || awaitsSession
        awaitsNewSpace = false
        awaitsSession = false
        guard let space else { return }
        actors.formUnion(arrived.filter { actor in
            actor != .player && (isBehindScreen || !Self.sharesCell(actor, space, world: world))
        })
    }

    @MainActor
    private static func sharesCell(
        _ actor: ReferenceKey, _ space: SceneSpace, world: any PackageWorld
    ) -> Bool {
        guard world.packageActorSpace(actor) == space else { return false }
        if case .interior = space {
            return true
        }
        guard
            let own = world.packageActorPosition(actor),
            let player = world.packageActorPosition(.player)
        else { return true }
        return CellCoordinate(containing: own) == CellCoordinate(containing: player)
    }
}

extension PackageCoordinator {
    /// A loaded save or a new game replaced the world. Actors of the old one leave at the next
    /// update without them, and the new ones may start on their seats. No package of the old
    /// world stays, on a loaded or an unloaded actor, so a scene of the new one gives its
    /// package again. No fragment of the old world runs.
    public func sessionReplaced() {
        instantEntries.awaitSession()
        startsNewGame = false
        restHasEnded = false
        for (actor, base) in registeredActors {
            dropSteps(of: actor)
            runtime?.unregister(actor: actor)
            let roll = world?.packageLeveledRoll(of: actor, base: base)
            _ = attempt { try runtime?.register(actor: actor, base: base, roll: roll) }
        }
        awaitingRebuild = []
        lostMounts = []
        boardings = [:]
        seatChanges = [:]
        packageStarts = [:]
        services = [:]
        escapes = [:]
        aliasRefreshSeconds = 0
        offscreen.reset()
    }

    /// The actor's walk ends. A seat it sits in waits for its next package, and one it only
    /// reserved is free again.
    func dropSteps(of actor: ReferenceKey) {
        let execution = executions.removeValue(forKey: actor)
        endTransientSteps(of: actor)
        heldSteps[actor] = nil
        seatTurns[actor] = nil
        leaveBoarding(actor)
        guard let execution else { return }
        if execution.runner.mover != nil {
            world?.stopPackageActor(mounts[actor] ?? actor)
        }
        if let seat = execution.seat, world?.packageActorSeat(actor) == seat {
            keptSeats[actor] = seat
            world?.unseatPackageActor(actor, from: nil)
        } else {
            world?.unseatPackageActor(actor, from: execution.seat)
        }
    }

    /// Ends the walk of each noted actor whose running step is on its way to a seat or a
    /// bed, and seats it at once.
    func enterFurnitureInstantly() {
        for actor in instantEntries.actors.sorted() {
            defer { instantEntries.finish(actor) }
            guard let execution = executions[actor] else { continue }
            for leaf in execution.runner.runningNodes {
                guard
                    let machine = execution.runner.running[leaf]?.machine,
                    [.sit, .sleep, .sandbox].contains(machine.kind), machine.state == .moving,
                    execution.seat(of: leaf) != nil
                else { continue }
                movement.waiting[actor] = nil
                world?.stopPackageActor(mounts[actor] ?? actor)
                step(actor, with: .arrived, leaf: leaf)
            }
        }
    }
}
