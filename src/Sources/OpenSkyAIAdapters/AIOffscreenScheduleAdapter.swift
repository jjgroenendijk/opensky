// The session side of the off-screen schedule: which persistent actors it runs, where a
// package place is while its cell is not loaded, and the move itself. The rules are in
// `OffscreenRoster`.

import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Each actor's plugin record and home, read once per session: a pass reads them all.
@MainActor
public final class OffscreenHomeCache {
    var homes: [ReferenceKey: PluginPlacement?] = [:]
    /// Every persistent placed actor of the load order, in key order.
    var roster: [ReferenceKey]?
    var listed: Set<ReferenceKey> = []
    /// The place of each "in cell" location, by cell.
    var cellPlaces: [FormID: OffscreenPlace?] = [:]
    /// The worldspace whose persistent cell each worldspace uses.
    var persistentWorlds: [String: String] = [:]
    /// The CELL a dead actor lies in, and where that was looked up.
    var bodyCells: [ReferenceKey: BodyCell] = [:]
    /// Whether each dead actor's zone never resets.
    var neverResets: [ReferenceKey: Bool] = [:]

    /// The last search of each actor that found no route.
    var failedRoutes: [ReferenceKey: FailedRoute] = [:]

    /// A search repeats its answer while its ends and every state a door reads are the same.
    struct FailedRoute: Equatable {
        let base: FormID
        let start: NavigationRouteEnd
        let goal: NavigationRouteEnd
        let doors: UInt64
    }

    struct BodyCell {
        let location: CellSceneLocation
        let worldspace: String?
        let cell: FormID?
    }

    public init() {}
}

/// Part of `AIWorldAdapter`, over the package state host.
public struct AIOffscreenScheduleAdapter {
    let game: any AIPackageStateHost
    let cache: OffscreenHomeCache
    let packageMoves: AIPackageMovesAdapter

    /// Every persistent placed actor, without the player, the dead, and the disabled. The
    /// game keeps each of them at a process level, whether its base is placed once or often.
    public func offscreenActors() -> [OffscreenActor] {
        roster().compactMap { key in
            guard
                game.worldState.component(ActorDeathState.self, for: key)?.isDead != true,
                let plugin = home(of: key)
            else { return nil }
            return placed(key, plugin: plugin)
        }
    }

    /// An actor the roster does not list, such as a guard placed as a temporary reference.
    public func offscreenArrival(_ actor: ReferenceKey) -> OffscreenActor? {
        guard
            actor != .player, !isListed(actor),
            game.worldState.component(ActorDeathState.self, for: actor)?.isDead != true,
            let plugin = home(of: actor)
        else { return nil }
        return placed(actor, plugin: plugin)
    }

    /// Where an actor in no loaded cell stands. Nil for a dead or a disabled one.
    func storedPlace(of actor: ReferenceKey) -> OffscreenPlace? {
        guard
            actor != .player,
            game.worldState.component(ActorDeathState.self, for: actor)?.isDead != true,
            let plugin = home(of: actor)
        else { return nil }
        return placed(actor, plugin: plugin)?.place
    }

    /// The actor where the world state has it, or nil while it is disabled.
    func placed(_ actor: ReferenceKey, plugin: PluginPlacement) -> OffscreenActor? {
        let world = game.worldState
        let enabling = EnableParentResolver(
            delta: { world.delta(for: $0) },
            parent: { parent in
                game.scripts.bridge?.formIDResolver
                    .flatMap { ReferenceKey.resolve(parent, using: $0) }
                    .flatMap { home(of: $0)?.entry }
            }
        )
        return OffscreenRoster.actor(
            actor, plugin: plugin, enabling: enabling, delta: world.delta(for: actor)
        )
    }

    private func isListed(_ actor: ReferenceKey) -> Bool {
        _ = roster()
        return cache.listed.contains(actor)
    }

    /// A reference where it stands now, or the actor's editor place. An "in cell" location
    /// is the editor place in the actor's own cell, else the cell's marker point.
    public func offscreenPlace(
        of location: Package.Location, actor: OffscreenActor
    ) -> OffscreenPlace? {
        let radius = Float(max(0, location.radius))
        switch location.kind {
        case .nearReference:
            return location.formID.flatMap { place(ofFormID: $0, radius: radius) }
        case .nearLinkedReference:
            let links = home(of: actor.key)?.entry.placedActor?.details.linkedReferences ?? []
            let keyword = FormID(location.value).nonNull
            return links.first { $0.keyword == keyword }
                .flatMap { place(ofFormID: $0.ref, radius: radius) }
        case .referenceAlias:
            guard let key = aliasReference(location.value, of: actor) else {
                return actor.place
            }
            return place(of: key, radius: radius)
        case .locationAlias:
            return aliasMarker(location.value, of: actor).flatMap { place(of: $0, radius: radius) }
                ?? actor.place
        case .nearEditorLocation:
            return home(of: actor.key).map { OffscreenRoster.editorPlace(of: $0, radius: radius) }
        case .inCell:
            guard let cell = location.formID else { return nil }
            if let home = home(of: actor.key), home.home == .interior(cell) {
                return OffscreenRoster.editorPlace(of: home, radius: radius)
            }
            return cellPlace(of: cell)
        default:
            return nil
        }
    }

    /// Whether the cell an enabled actor stands in is loaded, and is still built with it.
    func awaitsRebuild(_ actor: ReferenceKey) -> Bool {
        let place = home(of: actor).flatMap { placed(actor, plugin: $0) }?.place
            ?? game.worldState.delta(for: actor).flatMap(OffscreenRoster.spawnedPlace)
        guard let place, isLoaded(place) else { return false }
        return game.streamer.awaitsRebuild(of: place.location)
    }

    public func isLoaded(_ place: OffscreenPlace) -> Bool {
        OffscreenRoster.isLoaded(
            place, resident: game.streamer.residentCellLocations,
            worldspace: game.streamer.residentWorldspace
        )
    }

    /// The loaded doors that lead somewhere, by FormID. Each scene lists its doors, so no
    /// pass copies every resident reference.
    private func residentTeleportDoors() -> [RuntimeReferenceEntry] {
        let streamer = game.streamer
        let scenes = streamer.interiorScene.map { [$0] } ?? Array(streamer.composition.cells.values)
        return scenes.flatMap { scene in
            scene.doors.compactMap { door in
                door.destination == nil ? nil : scene.references.entry(for: door.reference)
            }
        }.sorted { $0.formID.rawValue < $1.formID.rawValue }
    }

    /// Writes the place into the cell that will draw the actor, so no other cell rebuilds.
    public func placeOffscreenActor(_ actor: ReferenceKey, at place: OffscreenPlace) {
        guard let bridge = game.scripts.bridge else { return }
        noteLeaving(actor, for: place)
        let transform = bridge.placement(of: actor)?.state.transform
        var rotation = transform?.placement.rotation ?? .zero
        rotation.z = place.heading ?? rotation.z
        let placed = ReferenceTransformOverride(
            position: place.point, rotation: rotation, scale: transform?.scale ?? 1
        )
        game.worldState.set(placed, for: actor, in: place.location)
        bridge.relocate(actor, to: place.location, worldspace: place.worldspace)
        game.streamer.actors.placeMovedActor(actor, at: placed)
    }

    /// An actor that leaves an interior may lock its doors behind it. Its doors are the far
    /// sides of the loaded doors that lead into it.
    private func noteLeaving(_ actor: ReferenceKey, for place: OffscreenPlace) {
        guard
            let plugin = home(of: actor),
            let leaving = placed(actor, plugin: plugin),
            case let .interior(cell) = leaving.place.location, place.location != .interior(cell),
            let lookup = game.streamer.placedRecords,
            !lookup.lockListActors(ofCell: cell).isEmpty
        else { return }
        let bridge = game.scripts.bridge
        let doors = residentTeleportDoors().compactMap { entry -> ReferenceKey? in
            guard
                let far = entry.placedReference?.teleportDestination?.door,
                lookup.interiorCell(holding: far) == cell
            else { return nil }
            return bridge?.referenceKey(forFormID: far)
        }
        let staying = offscreenActors()
            .filter { $0.key != actor && $0.place.location == .interior(cell) }.map(\.base)
        CellLockLists(worldState: game.worldState, streamer: game.streamer, bridge: bridge)
            .actorLeft((actor, leaving.base), cell: cell, doors: doors, staying: staying)
    }

    func roster() -> [ReferenceKey] {
        if let roster = cache.roster {
            return roster
        }
        guard let store = game.aiRecords?.locationStore else { return [] }
        let roster = OffscreenRoster.keys(
            placements: store.persistentPlacements, unique: store.uniqueActorReferences
        )
        cache.roster = roster
        cache.listed = Set(roster)
        return roster
    }

    /// Anywhere in the cell counts as being there.
    private func cellPlace(of cell: FormID) -> OffscreenPlace? {
        if let cached = cache.cellPlaces[cell] {
            return cached
        }
        guard
            let store = game.aiRecords?.locationStore, let lookup = game.streamer.placedRecords
        else { return nil }
        let place = lookup.location(ofCell: cell).flatMap { location in
            InCellPoint.point(
                of: cell, placements: store.persistentPlacements,
                records: InCellPoint.Records(lookup: lookup)
            ).map {
                OffscreenPlace(
                    location: location, worldspace: lookup.worldspaceEditorID(holding: cell),
                    point: $0, radius: OffscreenPlace.wholeCell
                )
            }
        }
        cache.cellPlaces[cell] = place
        return place
    }

    func home(of key: ReferenceKey) -> PluginPlacement? {
        if let cached = cache.homes[key] {
            return cached
        }
        let plugin = game.streamer.pluginPlacement(of: key)
        cache.homes[key] = plugin
        return plugin
    }

    func place(ofFormID formID: FormID, radius: Float) -> OffscreenPlace? {
        guard
            let bridge = game.scripts.bridge,
            let resolver = bridge.formIDResolver,
            let key = ReferenceKey.resolve(formID, using: resolver)
        else { return nil }
        return place(of: key, radius: radius)
    }

    private func aliasReference(_ alias: UInt32, of actor: OffscreenActor) -> ReferenceKey? {
        actor.aliasQuest.flatMap {
            game.scripts.bridge?.questRuntime?.aliasResolution().reference(alias: alias, in: $0)
        }
    }

    private func aliasMarker(_ alias: UInt32, of actor: OffscreenActor) -> ReferenceKey? {
        guard
            let quest = actor.aliasQuest,
            let id = game.scripts.bridge?.questRuntime?.aliasResolution()
                .location(alias: alias, in: quest),
            let marker = game.aiRecords?.locationStore?.location(id)?.location.worldMarker
        else { return nil }
        return game.scripts.bridge?.formIDResolver?.key(of: marker)
    }

    func place(of key: ReferenceKey, radius: Float) -> OffscreenPlace? {
        let key = key.namingPlayer
        let placement = game.scripts.bridge?.placement(of: key)
        let resident = game.streamer.cellLocation(of: key)
        guard
            let location = resident ?? placement?.location,
            let point = (resident == nil ? nil : packageMoves.packageActorPosition(key))
            ?? placement?.state.transform.position
        else { return nil }
        var place = OffscreenPlace(
            location: location,
            worldspace: resident == nil ? placement?.worldspace : worldspace(of: location),
            point: point, radius: radius
        )
        place.reference = PackagePlaceReference(
            key: key, kind: packageMoves.places.referenceKind(key)
        )
        place.heading = markerHeading(of: key)
        return place
    }

    private func worldspace(of location: CellSceneLocation) -> String? {
        guard case .exterior = location else { return nil }
        return game.streamer.residentWorldspace
    }

    /// `XMarkerHeading` and an idle marker turn the actor that walks to them
    /// (docs/skyrim/ai/package-schedules.md#travel-arrival).
    private func markerHeading(of key: ReferenceKey) -> Float? {
        guard
            let lookup = game.streamer.placedRecords,
            let marker = lookup.entry(for: key)?.placedReference,
            marker.base == InCellPoint.headingMarker
            || lookup.recordType(ofBase: marker.base) == "IDLM"
        else { return nil }
        return marker.placement.rotation.z
    }
}
