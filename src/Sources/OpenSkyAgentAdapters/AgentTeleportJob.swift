// One `debug.teleport` from request to settled player. It finds the cell, moves
// the camera or walks through a door, waits for the cells to load, then lets
// two frames pass so the reply reports where the player really stands.

import Foundation
public import OpenSkyAgentControl
public import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkySaveInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

@MainActor
public final class AgentTeleportJob {
    private enum Phase {
        case lookingUp
        case loadingGrid(CellCoordinate)
        case loadingInterior(FormID)
        case settling(untilFrame: Int)
    }

    static let timeoutSeconds = 120.0
    static let settleFrames = 2
    static let terrainClearance: Float = 32

    private let hub: AgentHub
    private var phase: Phase
    private var deadline: Double?
    private var lookup: Result<CellDirectoryEntry?, AgentFailure>?
    private var referenceLookup: Result<ReferenceLookup?, AgentFailure>?
    /// Where a reference outside the loaded cells stands, once its cell has loaded.
    private var exactFeet: SIMD3<Float>?
    /// The `--ref` found offline, so a loaded actor is met where it stands now.
    private var lookedUpReference: String?
    /// A saved facing; other moves keep the current one.
    private var exactYaw: Float?
    /// Radians up; a move without one looks level.
    private var exactPitch: Float?
    /// The exterior worldspace to stand in; nil keeps the current one.
    private var worldspace: String?
    /// Where a `coc` outside a fixed-dimensions world's area ends instead of its cell.
    private var areaCorner: SIMD2<Float>?
    /// A place below the terrain is raised, as `MoveTo` does.
    private var raisesFromTerrain = false
    /// A loaded save goes to the fallback spot when its cell is missing or does not load.
    private var fallsBack = false
    private var searchesFallbackSpot = false

    private var game: any AgentWorldHost {
        hub.game
    }

    public init(hub: AgentHub, target: AgentTeleportTarget) throws(AgentFailure) {
        self.hub = hub
        let streamer = hub.game.streamer
        guard let gameSession = hub.game.gameSession else { throw hub.notReady() }
        gameSession.isPlacedByLoad = false
        guard streamer.transitionInFlight == nil else {
            throw AgentFailure(.notReady, "a door transition is still loading")
        }
        CartSeats.leaveCartSeat(vehicleWorld: hub.hosts.vehicleWorld, session: hub.game.gameSession)
        switch target {
        case let .position(position, world):
            worldspace = world
            phase = .settling(untilFrame: 0)
            place(
                at: position,
                gameSession: gameSession,
                streamer: streamer,
                leavingInterior: world != nil
            )
            phase = settling()
        case let .reference(text):
            let reference: AgentReference
            do throws(AgentFailure) {
                reference = try hub.resolveReference(text)
            } catch where error.code == .notFound {
                guard let formID = FormID(token: text) else { throw error }
                lookedUpReference = text
                phase = .lookingUp
                try startReferenceLookup(formID)
                return
            }
            guard let feet = StandingSpots.standingSpot(of: reference.key, game: hub.game) else {
                throw AgentFailure(.notFound, "the reference has no placement")
            }
            phase = .settling(untilFrame: 0)
            place(
                at: feet,
                gameSession: gameSession,
                streamer: streamer,
                leavingInterior: false
            )
            phase = settling()
        case let .grid(x, y, world):
            worldspace = world
            phase = .lookingUp
            enterGrid(CellCoordinate(x: x, y: y))
        case let .cell(editorID):
            phase = .lookingUp
            try startLookup { CellDirectory.find(editorID: editorID, in: $0) }
        }
    }

    /// What asks for a place, which decides what happens when the player cannot stand there.
    public enum Arrival: Equatable, Sendable {
        case view
        /// A missing cell sends the player to the fallback spot.
        case save
        /// `MoveTo` on the player. A short move stays in the loaded cells.
        case script(isShort: Bool)
    }

    /// A stored place: its cell loads first, then the player stands at the exact spot.
    public init(
        hub: AgentHub, place: SavePlayerPlace, pitch: Float? = nil, arrival: Arrival = .view
    ) throws(AgentFailure) {
        self.hub = hub
        let streamer = hub.game.streamer
        guard hub.game.renderer != nil else { throw hub.notReady() }
        guard streamer.transitionInFlight == nil else {
            throw AgentFailure(.notReady, "a door transition is still loading")
        }
        CartSeats.leaveCartSeat(vehicleWorld: hub.hosts.vehicleWorld, session: hub.game.gameSession)
        exactFeet = place.feet
        exactYaw = place.yaw
        exactPitch = pitch
        worldspace = place.worldspace
        fallsBack = arrival == .save
        // A job can end without its last poll. The next job then clears the mark.
        hub.game.gameSession?.isPlacedByLoad = arrival == .save
        phase = .lookingUp
        if case let .script(isShort) = arrival {
            raisesFromTerrain = true
            if isShort, let gameSession = hub.game.gameSession {
                worldspace = nil
                phase = .settling(untilFrame: 0)
                let feet = Self.raised(
                    place.feet,
                    above: Self.terrainHeight(at: place.feet, in: streamer)
                )
                self.place(
                    at: feet, gameSession: gameSession, streamer: streamer, leavingInterior: false
                )
                phase = settling()
                return
            }
        }
        if fallsBack, Self.worldIsMissing(for: place, in: streamer.placedRecords) {
            try startFallback()
            return
        }
        switch place.cell {
        case .exterior:
            enterGrid(CellCoordinate(containing: place.feet))
        case let .interior(cell):
            try startLookup { CellDirectory.find(formID: cell, in: $0) }
        }
    }

    public var wait: AgentWait {
        AgentWait { [self] now in poll(now) }
    }

    private func poll(_ now: Double) -> AgentWaitStep {
        let step = step(now)
        if step.finish != nil {
            game.gameSession?.isPlacedByLoad = false
        }
        return step
    }

    private func step(_ now: Double) -> AgentWaitStep {
        let limit = deadline ?? now + Self.timeoutSeconds
        deadline = limit
        if now > limit {
            return .done(.failure(AgentFailure(
                .timeout,
                "the teleport did not finish in \(Int(Self.timeoutSeconds)) s"
            )))
        }
        do throws(AgentFailure) {
            return try advance()
        } catch {
            return .done(.failure(error))
        }
    }

    private func advance() throws(AgentFailure) -> AgentWaitStep {
        let streamer = game.streamer
        switch phase {
        case .lookingUp:
            try finishLookup()
        case let .loadingGrid(grid):
            guard
                streamer.composition.cells[grid] != nil,
                hub.isWorldLoaded else { return .wait }
            snapToGround(in: grid)
            phase = settling()
        case let .loadingInterior(cell):
            guard streamer.transitionInFlight == nil else { return .wait }
            guard streamer.interiorScene?.location == .interior(cell) else {
                guard fallsBack else {
                    throw AgentFailure(.failed, "the cell could not be loaded")
                }
                try startFallback()
                return .wait
            }
            useCOCMarker(in: streamer.interiorScene?.references, grid: nil)
            useLoadedReference()
            if let exactFeet, let gameSession = game.gameSession {
                place(
                    at: exactFeet,
                    gameSession: gameSession,
                    streamer: streamer,
                    leavingInterior: false
                )
            }
            phase = settling()
        case let .settling(untilFrame):
            guard
                hub.isWorldLoaded,
                game.simulationClock.frame >= untilFrame else { return .wait }
            // Boots on the ground: a placed height above the floor must not end in a fall.
            game.gameSession?.settlePlayerOnGround()
            let readout = AgentPlayerReadoutAdapter(hub: hub, game: hub.hosts)
            return try .done(.success(readout.playerState()))
        }
        return .wait
    }

    private func settling() -> Phase {
        .settling(untilFrame: game.simulationClock.frame + Self.settleFrames)
    }

    // MARK: - Cells by editor ID

    /// The cell a save falls back to when its marker is missing.
    private func centreOnFallbackCell() throws(AgentFailure) {
        guard searchesFallbackSpot else {
            throw AgentFailure(.notFound, "no reference with that FormID in the load order")
        }
        worldspace = Self.fallbackWorldspace
        centreOnExteriorCell(CellCoordinate(x: 0, y: 0), keepsInArea: false)
    }

    private func finishLookup() throws(AgentFailure) {
        if let referenceLookup {
            self.referenceLookup = nil
            switch try referenceLookup.get() {
            case nil:
                return try centreOnFallbackCell()
            case let .exterior(found):
                exactFeet = found.placement.position
                worldspace = found.worldspace
                enterGrid(CellCoordinate(containing: found.placement.position))
                return
            case let .interior(feet, entry):
                exactFeet = feet
                lookup = .success(entry)
            }
        }
        guard let lookup else { return }
        guard let entry = try lookup.get() else {
            guard fallsBack else {
                throw AgentFailure(.notFound, "no such cell in the load order")
            }
            try startFallback()
            return
        }
        switch entry {
        case let .exterior(_, world, grid):
            worldspace = world
            if exactFeet == nil {
                centreOnExteriorCell(grid)
            } else {
                enterGrid(grid)
            }
        case let .interior(cell, entryDoor):
            game.streamer.isHeld = false
            // Without a door leading in, the cell itself is the way in.
            guard game.streamer.requestDoorTransition(from: entryDoor ?? cell) == true else {
                throw AgentFailure(.notReady, "a door transition is still loading")
            }
            phase = .loadingInterior(cell)
        }
    }
}

// MARK: - Moving the player

extension AgentTeleportJob {
    private func startLookup(
        _ find: @escaping @Sendable (LoadOrderPlugins) -> CellDirectoryEntry?
    ) throws(AgentFailure) {
        guard let root = hub.dataRoot else {
            throw AgentFailure(.notReady, "no game data is loaded")
        }
        Task { [weak self] in
            let result = await Self.findCell(find, in: root)
            self?.lookup = result
        }
    }

    private func enterGrid(_ grid: CellCoordinate) {
        let streamer = game.streamer
        guard let gameSession = game.gameSession else { return }
        let center = areaCorner ?? Self.center(of: grid)
        // The height is a guess until the cell's terrain loads; then the
        // player is put on the ground.
        let height = streamer.sampleTerrain(at: center)?.height ?? 0
        place(at: SIMD3(center, height), gameSession: gameSession, streamer: streamer)
        phase = .loadingGrid(grid)
    }

    /// The terrain below a place outdoors; nil inside a building.
    static func terrainHeight(
        at feet: SIMD3<Float>, in streamer: any CellStreamerPort
    ) -> Float? {
        guard streamer.interiorScene == nil else { return nil }
        return streamer.sampleTerrain(at: SIMD2(feet.x, feet.y))?.height
    }

    /// 32 units above the terrain for a place below it.
    static func raised(_ feet: SIMD3<Float>, above terrain: Float?) -> SIMD3<Float> {
        guard let terrain, feet.z < terrain else { return feet }
        return SIMD3(feet.x, feet.y, terrain + terrainClearance)
    }

    private func snapToGround(in grid: CellCoordinate) {
        let streamer = game.streamer
        guard let gameSession = game.gameSession else { return }
        if areaCorner == nil {
            useCOCMarker(in: streamer.composition.cells[grid]?.references, grid: grid)
        }
        useLoadedReference()
        if let exactFeet {
            let terrain = raisesFromTerrain
                ? Self.terrainHeight(at: exactFeet, in: streamer) : nil
            let feet = Self.raised(exactFeet, above: terrain)
            place(at: feet, gameSession: gameSession, streamer: streamer)
            return
        }
        let center = areaCorner ?? Self.center(of: grid)
        guard let height = Self.gridGround(at: center, in: streamer.collision) else { return }
        place(at: SIMD3(center, height), gameSession: gameSession, streamer: streamer)
    }

    /// A city world hides the terrain under its streets, so the higher of the two is the
    /// ground. In a "no landscape" world the land counts only where nothing else is.
    public static func gridGround(
        at center: SIMD2<Float>, in collision: any CellStreamerCollisionPort
    ) -> Float? {
        let land = collision.sampleTerrain(at: center)
        let lifting = land.flatMap { $0.visibility == .hiddenWorld ? nil : $0.height }
        return [lifting, collision.topCollisionSurface(at: center)?.z].compactMap(\.self).max()
            ?? land?.height
    }

    /// A position or a reference stays in the current cell, because interior
    /// coordinates are local to their cell. A grid teleport leaves the interior.
    private func place(
        at feet: SIMD3<Float>,
        gameSession: any GameSessionPort,
        streamer: any CellStreamerPort,
        leavingInterior: Bool = true
    ) {
        let renderer = gameSession.renderer
        // The move is a picked start, so the world held by the main menu loads now.
        streamer.isHeld = false
        // An exact view is the picture itself, so nothing turns on top of it.
        if exactPitch != nil {
            gameSession.motion.freeTurn = FreeTurn()
        }
        let camera = SceneCamera.teleport(
            to: feet, yaw: exactYaw ?? gameSession.playerYaw, pitch: exactPitch ?? 0
        )
        if let worldspace, worldspace != streamer.worldspaceEditorID {
            streamer.enterWorldspace(worldspace, camera: camera)
        } else if leavingInterior, streamer.interiorScene != nil {
            streamer.leaveInterior(camera: camera)
        } else {
            streamer.moveStart(to: feet)
            renderer.camera = camera
            gameSession.reseedMovement(camera: camera)
        }
    }
}

/// The fixed area of a `WCTR` world and the fallback spot of a save
/// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).
extension AgentTeleportJob {
    /// `RiverwoodInnCenterMarker` in `Skyrim.esm`, the first plugin of every load order.
    private static let fallbackSpotID: UInt32 = 0x1DC0A
    static let fallbackSpot = FormID(fallbackSpotID)
    /// Without the marker, the game centres on cell 0, 0 of this world.
    static let fallbackWorldspace = "Tamriel"

    /// The corner a `coc` to `grid` ends at when the cell lies outside the world's area;
    /// nil when the player may stand in the cell.
    /// The game does not check its own fallback cell, so `keepsInArea` is false there.
    static func areaCorner(
        outside grid: CellCoordinate, centre: SIMD2<Int16>?, keepsInArea: Bool = true
    ) -> SIMD2<Float>? {
        guard keepsInArea else { return nil }
        let middle = SIMD3<Float>(grid.centre, 0)
        let moved = Worldspace.clamped(middle, centre: centre)
        return moved == middle ? nil : SIMD2(moved.x, moved.y)
    }

    /// True for a place in a worldspace no plugin has any more.
    static func worldIsMissing(
        for place: SavePlayerPlace,
        in records: PlacedRecordLookup?
    ) -> Bool {
        guard case .exterior = place.cell, let world = place.worldspace, let records else {
            return false
        }
        return records.worldspace(editorID: world) == nil
    }

    private func centreOnExteriorCell(_ grid: CellCoordinate, keepsInArea: Bool = true) {
        let streamer = game.streamer
        let world = streamer.placedRecords?
            .worldspace(editorID: worldspace ?? streamer.worldspaceEditorID)
        areaCorner = Self.areaCorner(
            outside: grid, centre: world?.fixedAreaCentre, keepsInArea: keepsInArea
        )
        enterGrid(areaCorner.map { CellCoordinate(containing: SIMD3($0, 0)) } ?? grid)
    }

    private func startFallback() throws(AgentFailure) {
        fallsBack = false
        searchesFallbackSpot = true
        lookup = nil
        exactFeet = nil
        exactYaw = nil
        worldspace = nil
        phase = .lookingUp
        try startReferenceLookup(Self.fallbackSpot)
    }
}

extension AgentTeleportJob {
    /// Stands the player where `coc` would, unless the request named an exact spot.
    /// An exterior cell's index also holds persistent references from other cells.
    private func useCOCMarker(in references: RuntimeReferenceIndex?, grid: CellCoordinate?) {
        guard exactFeet == nil, let references else { return }
        let placed = references.sortedEntries().compactMap(\.placedReference).filter { ref in
            grid.map { CellCoordinate(containing: ref.placement.position) == $0 } ?? true
        }
        let records = game.streamer.placedRecords.map { lookup in
            CenterOnCellMarker.Records(
                isStatic: { lookup.recordType(ofBase: $0) == "STAT" },
                arrival: { lookup.arrival(through: $0) }
            )
        }
        guard
            let marker = CenterOnCellMarker.placement(in: placed, records: records ?? .markersOnly)
        else { return }
        exactFeet = marker.position
        exactYaw = SceneCamera.yaw(ofRecordHeading: marker.rotation.z)
    }

    /// In front of a looked-up actor once its cell has loaded, not inside it.
    private func useLoadedReference() {
        guard let text = lookedUpReference else { return }
        lookedUpReference = nil
        guard
            let reference = attempt({ try hub.resolveReference(text) }),
            let spot = StandingSpots.standingSpot(of: reference.key, game: game)
        else { return }
        exactFeet = spot
    }

    // MARK: - References outside the loaded cells

    private func startReferenceLookup(_ formID: FormID) throws(AgentFailure) {
        guard let root = hub.dataRoot else {
            throw AgentFailure(.notReady, "no game data is loaded")
        }
        Task { [weak self] in
            let result = await Self.findReference(formID, in: root)
            self?.referenceLookup = result
        }
    }

    @concurrent
    nonisolated private static func findCell(
        _ find: @Sendable (LoadOrderPlugins) -> CellDirectoryEntry?,
        in root: GameDataRoot
    ) async -> Result<CellDirectoryEntry?, AgentFailure> {
        do {
            return try .success(find(loadOrder(root)))
        } catch {
            return .failure(AgentFailure(.failed, "could not read the load order: \(error)"))
        }
    }

    /// The same plugins and FormID space the session reads.
    nonisolated private static func loadOrder(_ root: GameDataRoot) throws -> LoadOrderPlugins {
        try ActiveLoadOrder.open(root: root).plugins
    }

    /// An interior reference also needs its cell's way in, found in the same read.
    nonisolated private enum ReferenceLookup: Sendable {
        case exterior(ExteriorPlacement)
        case interior(feet: SIMD3<Float>, entry: CellDirectoryEntry?)
    }

    @concurrent
    nonisolated private static func findReference(
        _ formID: FormID,
        in root: GameDataRoot
    ) async -> Result<ReferenceLookup?, AgentFailure> {
        do {
            let plugins = try loadOrder(root)
            switch CellDirectory.location(of: formID, in: plugins) {
            case nil:
                return .success(nil)
            case let .exterior(found):
                return .success(.exterior(found))
            case let .interior(cell, placement):
                let entry = CellDirectory.find(formID: cell, in: plugins)
                return .success(.interior(feet: placement.position, entry: entry))
            }
        } catch {
            return .failure(AgentFailure(.failed, "could not read the load order: \(error)"))
        }
    }

    private static func center(of grid: CellCoordinate) -> SIMD2<Float> {
        grid.centre
    }

    /// Finds where the player stands next to an actor or a reference.
    enum StandingSpots {
        /// Next to a loaded actor, where it stands now, or on a loaded reference.
        static func standingSpot(of key: ReferenceKey, game: any AgentWorldHost)
            -> SIMD3<Float>?
        {
            if let actor = game.actorWorld.combatActor(key: key) {
                // Rotation Z counts clockwise from north, so forward is (sin, cos).
                let front = SIMD2<Float>(sin(actor.heading), cos(actor.heading)) * actorStandOff
                return actor.feet + SIMD3(front, 0)
            }
            let entry = game.streamer.referenceEntry(key: key)
            return entry?.placedReference?.placement.position
                ?? entry?.placedActor?.placement.position
        }

        /// About two arm lengths: close enough to talk, far enough not to overlap.
        private static let actorStandOff: Float = 100
    }
}

extension AgentTeleportJob {
    /// Takes the player off a cart seat before a teleport.
    enum CartSeats {
        /// A cart seat pins the player to the cart every frame, so a teleport that kept
        /// it would put the player back at the cart's exterior spot inside the target cell.
        static func leaveCartSeat(
            vehicleWorld: any VehicleWorldPort, session: (any GameSessionPort)?
        ) {
            guard sitsOnCart(.player, links: vehicleWorld.vehicles.core.links) else { return }
            vehicleWorld.detach(.player)
            session?.playerSeat = nil
        }

        /// A fixed seat is a cart passenger's; a horse rider sits on a bone.
        static func sitsOnCart(_ rider: ReferenceKey, links: [ReferenceKey: VehicleLink]) -> Bool {
            guard case .fixed? = links[rider]?.seat else { return false }
            return true
        }
    }
}

extension AgentTeleportJob: AgentTeleportJobPort {}
