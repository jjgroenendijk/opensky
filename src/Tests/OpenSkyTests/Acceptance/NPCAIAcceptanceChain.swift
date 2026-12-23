// The AI gate's session: one guard, two navmesh cells with a door, and the
// shipping package, navigation, movement, perception, and combat runtimes,
// chained in app order. No `CellStreamer` or renderer: streaming has its own
// tests. Real-data half: `NPCAIAcceptanceRealDataTests`.

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyAIPackages
import OpenSkyCells
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyConditions
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
import OpenSkyPlayer
@testable import OpenSkyRenderCore
import OpenSkyWorldConditions
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd

@MainActor
final class NPCAIAcceptanceChain {
    // MARK: - The world

    static let guardKey = ReferenceKey.plugin(name: "m16.esm", objectID: 0x10)
    static let guardBase = FormID(0x600)
    static let marketCell = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
    static let innCell = CellSceneLocation.interior(FormID(0x200))
    /// The market door, and its pair inside the inn.
    static let marketDoor = FormID(0xA00)
    static let innDoor = FormID(0xB00)
    /// Where the two navmesh sheets sit on +X. The door stands between them.
    static let marketOrigin: Float = 0
    static let innOrigin: Float = 400
    static let marketDoorPosition = SIMD3<Float>(180, 20, 0)
    static let innDoorPosition = SIMD3<Float>(420, 20, 0)
    /// Where the guard starts its day, and where its evening package sends it.
    static let postPosition = SIMD3<Float>(20, 20, 0)
    static let bedPosition = SIMD3<Float>(560, 20, 0)

    // MARK: - The runtimes

    var navigation = RuntimeNavigationGraph()
    var movement = NPCMovementRuntime()
    var packages: ActorPackageRuntime
    lazy var perception = PerceptionRuntime(settings: .synthetic, world: self)
    private(set) lazy var combat = CombatLoopRuntime(settings: .synthetic, world: self)

    /// The game clock the package schedule is read against. Advanced by the
    /// route, never by wall time.
    var clock = GameClock(hour: 8)
    /// Where the player is standing and how loudly it is moving, which is the
    /// whole of what the perception pass is told about it. It starts past
    /// `fSneakMaxDistance` even outdoors, so the guard's turn in place at the
    /// start of its walk perceives nothing until the route moves the player.
    var playerFeet = SIMD3<Float>(-6000, 20, 0)
    var playerGait: LocomotionGait? = .walk
    /// Segments this predicate answers true for are blocked, which is how the
    /// route breaks line of sight without building a wall.
    var sightBlocked: (SIMD3<Float>, SIMD3<Float>) -> Bool = { _, _ in false }

    /// Where the guard is standing. Written by the mover, read by perception and
    /// by combat, which is exactly the direction the app's data flows.
    var guardFeet = postPosition
    var guardIsDead = false
    var guardHealth: Float = 1
    /// Stored regard, written through the combat world seam exactly as the app
    /// writes it through `WorldStateStore`.
    var hostilityState: [ReferenceKey: ActorHostility] = [:]

    /// Everything the route wants to assert on afterwards, recorded as it
    /// happens rather than reconstructed from an end state.
    var doorCrossings: [FormID] = []
    var settlePoints: [NPCMovementPersistence] = []
    var packageSelections: [PackageActorReadout] = []
    var packageResumeLog: [ReferenceKey] = []
    var visitedPhases: Set<CombatBehaviorPhase> = []

    init() throws {
        let store = try NPCAIAcceptanceFixture.packageStore()
        packages = ActorPackageRuntime(store: store, conditionFunctions: .standard)

        navigation.routes = Self.routes
        try packages.register(actor: Self.guardKey, base: Self.guardBase)
        packages.onSelectionChanged = { [weak self] readout in
            self?.packageSelections.append(readout)
        }
        movement.onDoorCrossing = { [weak self] _, door in
            self?.doorCrossings.append(door)
        }
        movement.onPersist = { [weak self] persistence in
            self?.settlePoints.append(persistence)
        }
        combat.behaviorSettings = .quick
    }

    // MARK: - Driving

    /// One frame, in the order `GameViewController` advances these systems:
    /// movement first, because everything after it reads where actors ended up;
    /// then packages, which may issue the next move; then combat, which reads
    /// awareness; then perception last, which describes the world as it now is.
    func frame(dt: Float = CombatLoopRuntime.fixedStepSeconds) {
        movement.advance(by: dt, world: movementWorld())
        guardFeet = movement.readouts().first { $0.actor == Self.guardKey }?.feetPosition
            ?? guardFeet
        packages.advance(clock: clock) { _ in ConditionContext(clock: self.clock) }
        combat.advance(by: dt)
        perception.advance(by: dt)
        if let phase = combat.phase(of: Self.guardKey) {
            visitedPhases.insert(phase)
        }
    }

    /// Runs up to `frames` frames, stopping as soon as `until` holds. Returns
    /// whether it stopped early, so a route step asserts on the condition rather
    /// than on a frame count nobody can check.
    @discardableResult
    func run(frames: Int, until: () -> Bool = { false }) -> Bool {
        for _ in 0 ..< frames {
            if until() {
                return true
            }
            frame()
        }
        return until()
    }

    /// Moves the clock forward without simulating the hours in between, which is
    /// what the Runtime State time controls do.
    func setHour(_ hour: Float) {
        clock = GameClock(hour: hour)
    }

    /// Starts the guard walking to `point` through the real graph, exactly as
    /// `CellStreamer.moveActor` does.
    @discardableResult
    func moveGuard(to point: SIMD3<Float>) -> NPCMoveCommandResult {
        let result = findPath(NavigationPathQuery(
            start: guardFeet,
            target: point,
            capsuleRadius: PlayerCapsule.standard.radius
        ))
        guard case let .path(path) = result else {
            guard case let .miss(reason) = result else { return .noPath(.disconnected) }
            return .noPath(reason)
        }
        let started = movement.start(NPCMoveStart(
            actor: Self.guardKey,
            formID: FormID(0x1000),
            placement: PlacedReference.Placement(position: guardFeet, rotation: .zero),
            scale: 1,
            capsule: .standard,
            configuration: .synthetic,
            path: path
        ))
        return started ? .started : .moverCapReached
    }

    func setGuardHostile(_ hostile: Bool) {
        combat.setHostility(hostile ? .hostile : .neutral, on: Self.guardKey)
    }

    /// Takes the guard down to `fraction` of its health, which is what makes it
    /// break off rather than fight to the end.
    func woundGuard(to fraction: Float) {
        guardHealth = fraction
    }

    var packageResumes: [ReferenceKey] {
        packageResumeLog
    }

    var guardMovement: NPCMovementReadout? {
        movement.readouts().first { $0.actor == Self.guardKey }
    }

    var guardPackage: PackageActorReadout? {
        packages.readouts().first { $0.actor == Self.guardKey }
    }

    var guardDetection: DetectionPairState {
        perception.state(observer: Self.guardKey, target: .player)
    }

    // MARK: - Wiring

    /// The scene of one cell with its sheet and its end of the door.
    private static func scene(of cell: CellSceneLocation) throws -> CellScene {
        let isMarket = cell == marketCell
        let door = isMarket ? marketDoor : innDoor
        let position = isMarket ? marketDoorPosition : innDoorPosition
        return try NavigationRuntimeFixture.scene(
            location: cell,
            navmeshes: [NPCAIAcceptanceFixture.sheet(
                id: isMarket ? 0x100 : 0x200, origin: isMarket ? marketOrigin : innOrigin,
                door: door.rawValue
            )],
            doors: [NavigationRuntimeFixture.placedDoor(
                reference: door.rawValue,
                destination: (isMarket ? innDoor : marketDoor).rawValue,
                position: position
            )],
            interactions: [door: NavigationRuntimeFixture.doorInteraction(
                reference: door.rawValue, position: position
            )]
        )
    }

    /// The route over whole navmeshes, which plans the door between the two cells.
    private static var routes: NavmeshRouteMap {
        var market = NavmeshRouteNode(
            navmesh: FormID(0x100), location: .exterior(world: FormID(0x3C), x: 0, y: 0)
        )
        market.centre = SIMD3(marketOrigin + 100, 40, 0)
        market.doors = [marketDoor]
        var inn = NavmeshRouteNode(navmesh: FormID(0x200), location: .interior(cell: FormID(0x200)))
        inn.centre = SIMD3(innOrigin + 100, 40, 0)
        inn.doors = [innDoor]
        return NavmeshRouteMap(nodes: [market, inn], doors: [
            marketDoor: NavmeshRouteDoor(position: marketDoorPosition, destination: innDoor),
            innDoor: NavmeshRouteDoor(position: innDoorPosition, destination: marketDoor)
        ])
    }

    private static func cell(at point: SIMD3<Float>) -> CellSceneLocation {
        point.x < innOrigin ? marketCell : innCell
    }

    /// Plans with the walker's own cell loaded, as the streamer does: an interior and the
    /// exterior are never loaded together.
    private func findPath(_ query: NavigationPathQuery) -> NavigationPathResult {
        let cell = Self.cell(at: query.start)
        if navigation.installedCells[cell] == nil, let scene = try? Self.scene(of: cell) {
            navigation.retainCells([])
            navigation.setCell(cell, scene: scene)
        }
        var query = query
        query.targetSpace = Self.cell(at: query.target) == Self.innCell
            ? .interior(FormID(0x200)) : .world(FormID(0x3C))
        return navigation.findPath(query)
    }

    /// The world the mover walks in: flat ground, nothing in the way, the real
    /// graph for repaths, and a cell answer that flips at the door so the
    /// hand-off the gate asserts on is produced rather than announced.
    private func movementWorld() -> NPCMovementWorld {
        NPCMovementWorld(
            sampleGround: { _ in TerrainGroundSample(height: 0, normal: SIMD3(0, 0, 1)) },
            collisionQuery: { _ in [] },
            repath: { [weak self] query in
                self?.findPath(query) ?? .miss(.disconnected)
            },
            cellAt: { Self.cell(at: $0) }
        )
    }
}
