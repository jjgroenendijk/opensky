// Where an actor stands when it comes into the loaded area, and after a rest
// (docs/skyrim/actors/unloaded-actors.md#arriving-in-the-loaded-area).

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The actors that get a place on the navmesh in this update.
struct PackageArrivals {
    var actors: [ReferenceKey] = []
    /// The wide place each actor stands in, by the step it had before this update.
    var spreads: [ReferenceKey: NavigationSpread] = [:]
    /// A new game places its actors by a rule of its own, and leaves the others.
    var startsGame = false
}

extension PackageCoordinator.FrameSteps {
    /// The pass over the actors no loaded cell holds.
    func advanceOffscreen(by delta: Float, clock: GameClock, residents: Set<ReferenceKey>) {
        guard
            let world = host.world as? any OffscreenScheduleWorld,
            host.instantEntries.hasEveryCell(isCovered: world.isWorldCovered)
        else { return }
        host.offscreen.ridden = host.instantEntries.waitingRides.filter {
            host.registeredActors[$0.value] == nil
        }
        host.offscreen.advance(
            world: world, clock: clock, frameSeconds: delta, residents: residents
        ) { host.conditionContext(clock: clock) }
    }

    /// A loaded save places nobody. An actor that is not persistent was placed already.
    func arrivals(_ arrived: [ReferenceKey], hasNewSession: Bool) -> PackageArrivals {
        guard
            let world = host.world as? any OffscreenScheduleWorld, let clock = world.packageClock
        else { return PackageArrivals() }
        var arrivals = PackageArrivals()
        if host.restHasEnded {
            arrivals.actors = host.registeredActors.keys.sorted()
        } else {
            arrivals.startsGame = hasNewSession && host.startsNewGame
            if !arrived.isEmpty {
                host.startsNewGame = false
            }
            guard !hasNewSession || arrivals.startsGame else { return arrivals }
            arrivals.actors = arrived.filter { world.offscreenArrival($0) == nil }
        }
        guard !arrivals.actors.isEmpty else { return arrivals }
        let spreads = PackageSpreads(
            host: host, world: world, clock: clock,
            unloaded: Dictionary(world.offscreenActors().map { ($0.key, $0) }) { first, _ in first }
        )
        for actor in arrivals.actors {
            arrivals.spreads[actor] = spreads.spread(of: actor)
            arrivals.spreads[actor]?.startsGame = arrivals.startsGame
        }
        return arrivals
    }
}

/// Finds the wide place an actor stands in.
@MainActor
struct PackageSpreads {
    let host: PackageCoordinator
    let world: any OffscreenScheduleWorld
    let clock: GameClock
    /// Every persistent actor and its place, loaded or not.
    let unloaded: [ReferenceKey: OffscreenActor]

    func spread(of actor: ReferenceKey) -> NavigationSpread? {
        guard
            !world.packageActorHoldsIdleMarker(actor),
            let execution = execution(of: actor), let feet = world.packageActorPosition(actor)
        else { return nil }
        let space = world.packageActorSpace(actor)
        return execution.runner.runningNodes.lazy.compactMap { node -> NavigationSpread? in
            guard
                let leaf = execution.runner.running[node],
                let spread = leaf.spread(values: execution.values),
                SceneSpace.match(leaf.machine.setup.placeSpace, space)
            else { return nil }
            let offset = SIMD2(feet.x - spread.center.x, feet.y - spread.center.y)
            return simd_length(offset) <= spread.radius ? spread : nil
        }.first
    }

    /// The running steps of the actor's package, or those it would start with.
    private func execution(of actor: ReferenceKey) -> PackageOverrideExecution? {
        guard let package = host.runtime?.currentPackage(for: actor) else { return nil }
        let running = host.executions[actor] ?? host.offscreen.runs[actor]?.execution
        if let running, running.package == package.package.formID {
            return running
        }
        return unloaded[actor].map { listed in
            var listed = listed
            listed.aliasQuest = host.runtime?.holdingQuest(for: actor)
            return host.offscreen.opening(
                of: package, actor: listed, world: world,
                (clock, host.conditionContext(clock: clock))
            )
        }
    }
}

extension PackageCoordinator.Placement {
    /// A seated actor keeps its seat, and one that flies or lies down its place. The steps of
    /// the others go on from where they stand now.
    func place(_ arrivals: PackageArrivals) {
        guard let world = owner.world as? any OffscreenScheduleWorld else { return }
        for actor in arrivals.actors {
            let spread = arrivals.spreads[actor]
            guard
                spread != nil || !arrivals.startsGame,
                !isBusy(actor, world: world), !world.packageActorFlies(actor),
                !world.packageActorIsDown(actor), world.packageActorSeat(actor) == nil,
                world.placeOnNavmesh(actor, spread: spread, heading: heading(of: actor, world))
            else { continue }
            owner.goOnFromHere(actor)
        }
    }

    private func heading(
        of actor: ReferenceKey, _ world: any OffscreenScheduleWorld
    ) -> Float? {
        owner.executions[actor]?.runner.running.values.lazy
            .compactMap { $0.machine.setup.placeReference?.key }
            .compactMap { world.offscreenTarget($0)?.place.heading }.first
    }
}

extension PackageRunningLeaf {
    /// A Travel spreads its actors over a wide place or a cell, a Sandbox and a LockDoors
    /// over any place.
    fileprivate func spread(values: [Int8: Package.DataValue]) -> NavigationSpread? {
        let isWholeCell = location(among: values)?.kind == .inCell
        switch leaf.kind {
        case .sandbox, .lockDoors: break
        case .travel where isWholeCell || machine.radius > Self.leastSpreadRadius: break
        default: return nil
        }
        return NavigationSpread(
            center: machine.destination ?? machine.center,
            radius: isWholeCell ? NavigationSpread.largestRadius : machine.radius,
            triesPreferred: leaf.kind == .sandbox
        )
    }

    /// The place input of the step. A leaf without inputs takes the first of the package.
    private func location(among values: [Int8: Package.DataValue]) -> Package.Location? {
        guard !leaf.inputIndexes.isEmpty else {
            return values.keys.sorted().lazy.compactMap { index in
                if case let .location(location)? = values[index] { location } else { nil }
            }.first
        }
        let inputs = PackageProcedureInputs(
            leaf: leaf, values: values, objectLists: [:], start: .zero, seed: 0
        )
        let position = PackageProcedureParameters.table[leaf.kind]?.place
        guard case let .location(location)? = inputs.value(at: position) else { return nil }
        return location
    }

    private static let leastSpreadRadius: Float = 200
}

extension PackageCoordinator {
    /// The actor was put somewhere else, or came off its mount, so its steps ask for their
    /// walks again.
    func goOnFromHere(_ actor: ReferenceKey) {
        guard
            let execution = executions[actor],
            execution.runner.mover != nil || movement.waiting[actor] != nil,
            var session = session(for: actor)
        else { return }
        movement.forget(actor)
        world?.unseatPackageActor(actor, from: nil)
        executions[actor]?.seat = nil
        let commands = changeTree(of: actor) { $0.changeLevel(host: &session) }
        apply(commands, actor: actor, endedBefore: execution.isDone)
    }
}
