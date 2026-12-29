// The paths, the speed, and the lines of actors that no loaded cell holds
// (docs/skyrim/actors/unloaded-actors.md#moving-while-unloaded).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyNavigation
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

struct AIOffscreenPathAdapter {
    let game: any AIPackageStateHost
    let schedule: AIOffscreenScheduleAdapter

    // MARK: - Paths

    func path(of actor: OffscreenActor, to goal: OffscreenPlace) -> [OffscreenPathPoint]? {
        guard
            let routes = game.streamer.navmeshRoutes,
            let start = navmesh(at: actor.place), let end = navmesh(at: goal)
        else { return nil }
        let search = OffscreenHomeCache.FailedRoute(
            base: actor.base, start: NavigationRouteEnd(navmesh: start, point: actor.place.point),
            goal: NavigationRouteEnd(navmesh: end, point: goal.point),
            doors: game.worldState.revision(of: [.enableState, .lock, .inventory, .factions])
        )
        guard schedule.cache.failedRoutes[actor.key] != search else { return nil }
        let doors = DoorCheck(game: game, actor: actor.key, base: actor.base)
        let points = routes.outline(from: search.start, to: search.goal, passes: doors.mayPass)
        schedule.cache.failedRoutes[actor.key] = points == nil ? search : nil
        return points?.map { OffscreenPathPoint(place: place(of: $0), isArrival: $0.isArrival) }
    }

    /// Whether a route joins each point to the one before it. The one behind a load door has
    /// the door before it.
    func connects(_ points: [OffscreenPathPoint], of actor: OffscreenActor) -> Bool {
        guard let routes = game.streamer.navmeshRoutes else { return false }
        let doors = DoorCheck(game: game, actor: actor.key, base: actor.base)
        let ends = ([actor.place] + points.map(\.place)).map { place in
            navmesh(at: place).map { NavigationRouteEnd(navmesh: $0, point: place.point) }
        }
        return zip(points, zip(ends, ends.dropFirst())).allSatisfy { point, leg in
            guard let from = leg.0, let end = leg.1 else { return false }
            return point.isArrival
                || routes.outline(from: from, to: end, passes: doors.mayPass) != nil
        }
    }

    func navmesh(at place: OffscreenPlace) -> FormID? {
        guard let routes = game.streamer.navmeshRoutes else { return nil }
        let space: NavigationTargetSpace? = switch place.location {
        case let .interior(cell): .interior(cell)
        case .exterior:
            place.worldspace
                .flatMap { schedule.packageMoves.worldspaces?.formID(ignoringCaseOf: $0) }
                .map { .world($0) }
        }
        return space.flatMap {
            routes.navmesh(
                at: place.point, in: $0, loaded: game.streamer.loadedNavmesh(among:at:)
            )
        }
    }

    private func place(of point: NavmeshOutlinePoint) -> OffscreenPlace {
        switch point.location {
        case let .interior(cell):
            OffscreenPlace(location: .interior(cell), worldspace: nil, point: point.point)
        case let .exterior(world, _, _):
            OffscreenPlace(
                location: .exterior(CellCoordinate(containing: point.point)),
                worldspace: schedule.packageMoves.worldspaces?.editorID(of: world),
                point: point.point
            )
        }
    }

    /// The plain numbers of the race's walking type, or of the default type.
    func speed(of actor: OffscreenActor, runs: Bool) -> Float {
        plainSpeed(
            of: race(of: actor), slot: "WKMV", runs: runs,
            otherwise: MovementTypeStore.PlayerGait.walking
        )
    }

    /// The plain numbers of the race's flying type. Nil for an actor that may not fly.
    func flightSpeed(of actor: OffscreenActor, runs: Bool) -> Float? {
        guard
            let race = race(of: actor), race.flags.contains(.flies),
            game.scripts.bridge?.scriptedState(of: actor.key)
                .flag(ScriptedStateName.allowFlying) ?? true
        else { return nil }
        return plainSpeed(
            of: race, slot: "FLMV", runs: runs, otherwise: DragonFlightSettings.flyingType
        )
    }

    private func race(of actor: OffscreenActor) -> Race? {
        let identity = (game.aiRecords?.actorValueBaselines?.resolver)
            .map(ActorIdentityRecords.init(resolver:))
        let roll = identity.map {
            game.worldState.leveledRoll(
                of: actor.key, base: actor.base, with: $0.templates.leveling
            )
        }
        return identity?.race(ofBase: actor.base, roll: roll)
            .flatMap { identity?.races[$0.rawValue] }
    }

    private func plainSpeed(
        of race: Race?, slot: FourCC, runs: Bool, otherwise editorID: String
    ) -> Float {
        guard
            let types = game.aiRecords?.movementTypes,
            let speeds = race?.details.baseMovementType(slot)
                .flatMap({ types.type(formID: $0)?.speeds })
                ?? types.type(editorID: editorID)?.speeds
        else { return 0 }
        return runs ? speeds.forwardRun : speeds.forwardWalk
    }

    // MARK: - Patrols

    func patrol(from start: Package.Target, actor: OffscreenActor) -> [OffscreenPatrolStop] {
        guard
            let location = start.referenceLocation,
            let first = schedule.offscreenPlace(of: location, actor: actor)?.reference?.key
        else { return [] }
        return patrolStops(from: first)
    }

    private func patrolStops(from first: ReferenceKey) -> [OffscreenPatrolStop] {
        guard let lookup = game.streamer.placedRecords else { return [] }
        return lookup.linkedKeys(from: first).compactMap { key in
            guard
                let entry = lookup.entry(for: key),
                let point = AIPackageMovesAdapter.Places.placedPosition(entry),
                var place = schedule.place(of: key, radius: 0)
            else { return nil }
            place.point = point
            let details = entry.placedReference?.details ?? entry.placedActor?.details
            return OffscreenPatrolStop(
                place: place, seconds: details?.patrols.first?.idleTime ?? 0
            )
        }
    }

    func target(_ reference: ReferenceKey) -> OffscreenTarget? {
        schedule.place(of: reference, radius: 0).map { place in
            var target = OffscreenTarget(place: place)
            target.isDead = game.worldState.component(ActorDeathState.self, for: reference)?
                .isDead == true
            target.isGone = game.scripts.bridge?.placement(of: reference)
                .map { !$0.state.enableState.isEnabled || $0.state.deletion.isDeleted } ?? false
            return target
        }
    }
}

extension AIOffscreenPathAdapter {
    /// Whether an unloaded actor may use a load door: the test of a loaded one, read from the
    /// records where the door is not loaded.
    final class DoorCheck {
        private let game: any AIPackageStateHost
        private let actor: ReferenceKey
        private let base: FormID
        private var answers: [FormID: Bool] = [:]
        private lazy var inventory = game.runtimeState.conditionContext().inventory

        init(game: any AIPackageStateHost, actor: ReferenceKey, base: FormID) {
            self.game = game
            self.actor = actor
            self.base = base
        }

        func mayPass(_ door: FormID) -> Bool {
            if let known = answers[door] {
                return known
            }
            let passes = facts(of: door).map { facts, placed in
                ActorDoorRule.mayPass(
                    facts, owns: { self.owns(placed) },
                    carries: { (self.inventory.count(of: $0, in: self.actor) ?? 0) > 0 }
                )
            } ?? false
            answers[door] = passes
            return passes
        }

        private func facts(of door: FormID) -> (ActorDoorFacts, PlacedReference)? {
            guard
                let resolver = game.scripts.bridge?.formIDResolver,
                let key = ReferenceKey.resolve(door, using: resolver),
                let entry = game.streamer.referenceEntry(key: key)
                ?? game.streamer.placedRecords?.entry(for: key),
                let placed = entry.placedReference
            else { return nil }
            let lock = ReferenceLockState.resolve(
                baseline: placed.lock,
                delta: game.worldState.component(ReferenceLockState.self, for: key)
            )
            var facts = ActorDoorFacts()
            facts.isPresent = game.worldState.resolvedState(for: entry).enableState.isEnabled
            facts.isInaccessible = placed.isInaccessible
            facts.isLocked = lock?.isLocked == true
            facts.key = lock?.key
            return (facts, placed)
        }

        private func owns(_ door: PlacedReference) -> Bool {
            guard let owner = door.owner, !owner.isNull else { return false }
            if owner == base {
                return true
            }
            guard
                let bridge = game.scripts.bridge,
                let faction = bridge.referenceKey(forFormID: owner),
                case let rank?? = bridge.factionRank(of: actor, in: faction)
            else { return false }
            return Int32(rank) >= (door.ownerFactionRank ?? 0)
        }
    }
}
