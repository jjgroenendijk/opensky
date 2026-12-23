// Failed paths of a loaded actor: the count, and the move along the fallback path.
// Rules: docs/skyrim/ai/failed-paths.md.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyNavigation
import OpenSkyRenderCore
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerNPCPathFailureTests {
    private static let actor = CellStreamerNPCMovementTests.actor
    private static let feet = SIMD3<Float>(30, 30, 0)

    @MainActor
    private final class Session {
        var saved: PathFailureState?
        var isTalking = false
        var isLoading = false
        var holdsStill = false
        var isDrawn = true
        var seatsLeft = 0
        var loaded: [ReferenceKey: PathFailureState]?
        var camera: NPCFallbackCamera?

        func hooks() -> NPCPathFallbackHooks {
            NPCPathFallbackHooks(
                isLoading: { [self] in isLoading },
                talker: { [self] in isTalking ? actor : nil },
                holdsStill: { [self] _ in holdsStill },
                leaveSeat: { [self] _ in seatsLeft += 1 },
                isDrawn: { [self] _ in isDrawn }, camera: { [self] in camera },
                failures: { [self] _ in saved },
                setFailures: { [self] _, state, _ in saved = state },
                takeLoaded: { [self] in
                    defer { loaded = nil }
                    return loaded
                }
            )
        }
    }

    private static func streamer(_ session: Session) throws -> CellStreamer {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        streamer.actors.npcPathFallback = session.hooks()
        #expect(streamer.actors.npcPathFallback != nil)
        return streamer
    }

    private static func load(_ session: Session, _ state: PathFailureState) {
        session.saved = state
        session.loaded = [actor: state]
    }

    /// Three failures off the navmesh, which plan a move.
    private static func planMove(_ streamer: CellStreamer) throws -> PathFallbackMove {
        for _ in 0 ..< 3 {
            fail(streamer, feet: SIMD3(220, 30, 0), goal: SIMD3(30, 30, 0))
        }
        return try #require(move(of: streamer))
    }

    private static func move(of streamer: CellStreamer) -> PathFallbackMove? {
        streamer.npcMovementState.pathFailures.moves[actor]
    }

    private static func step(_ streamer: CellStreamer, seconds: Float) {
        for _ in 0 ..< Int((seconds / 0.1).rounded()) {
            streamer.actors.advanceNPCMovement(frameTime: 0.1)
        }
    }

    private static func fail(
        _ streamer: CellStreamer, feet: SIMD3<Float> = feet, goal: SIMD3<Float> = SIMD3(150, 30, 0),
        isCombat: Bool = false
    ) {
        streamer.actors.movers.notePathOutcome(of: actor, .failed(NPCPathFailure(
            cause: .stuck, feet: feet, cell: nil, goal: goal,
            zone: NavigationAvoidZone(center: feet, radius: 20, cost: 32), isCombat: isCombat
        )))
    }

    @Test func aSearchThatFindsNothingCountsAndACompletedPathClears() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        for count in 1 ... 2 {
            #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(-3000, 30, 0)) != .started)
            #expect(session.saved?.count == count)
        }
        #expect(streamer.actors.moveActor(Self.actor, to: SIMD3(150, 30, 0)) == .started)
        #expect(session.saved?.count == 2, "a new path is not enough")
        for _ in 0 ..< 600 where streamer.actors.isActorWalking(Self.actor) {
            streamer.actors.advanceNPCMovement(frameTime: 1 / 60)
        }
        #expect(session.saved == nil)
    }

    @Test func aFightOrATalkWithThePlayerClearsTheCount() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        Self.fail(streamer)
        #expect(session.saved?.count == 1)
        Self.fail(streamer, isCombat: true)
        #expect(session.saved == nil)
        Self.fail(streamer)
        session.isTalking = true
        streamer.actors.advanceNPCMovement(frameTime: 1 / 60)
        #expect(session.saved == nil)
    }

    /// The count of a loaded save, of an actor that did not fail since.
    @Test func aTalkClearsACountFromASave() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        Self.load(session, PathFailureState(count: 2, place: Self.feet, space: nil))
        session.isTalking = true
        streamer.actors.advanceNPCMovement(frameTime: 1 / 60)
        #expect(session.saved == nil)
    }

    @Test func theZoneAheadOfAStuckWalkerGoesIntoOneRequest() throws {
        let streamer = try Self.streamer(Session())
        Self.fail(streamer)
        let first = streamer.npcMovementState.pathFailures.takeZone(of: Self.actor)
        let second = streamer.npcMovementState.pathFailures.takeZone(of: Self.actor)
        #expect(first?.cost == 32)
        #expect(second == nil)
    }

    /// A thin actor finds the way, so nobody moves and the count starts again.
    @Test func aThinPathThatWorksNeedsNoMove() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        for _ in 0 ..< 3 {
            Self.fail(streamer)
        }
        #expect(session.saved == nil)
        #expect(streamer.npcMovementState.pathFailures.moves.isEmpty)
    }

    /// An actor off the navmesh moves along the path from the goal: after 5 s in view, at
    /// once when it is not drawn and the point is off the picture.
    @Test(arguments: [true, false])
    func anActorOffTheNavmeshMovesAlongTheFallbackPath(isSeen: Bool) throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        if !isSeen {
            session.isDrawn = false
            session.camera = NPCFallbackCamera(
                eye: SIMD3(100, 0, 5000), forward: SIMD3(0, 1, 0), up: SIMD3(0, 0, 1),
                frustum: Frustum(viewProjection: matrix_identity_float4x4)
            )
        }
        for _ in 0 ..< 3 {
            Self.fail(streamer, feet: SIMD3(220, 30, 0), goal: SIMD3(30, 30, 0))
        }
        let point = try #require(
            streamer.npcMovementState.pathFailures.moves[Self.actor]?.point
        )
        // The path keeps the actor's radius from the corners of the small triangles.
        #expect(simd_distance(point, SIMD3(100, 30, 0)) < 10)
        var seconds: Float = 0
        while streamer.npcMovementState.pathFailures.moves[Self.actor] != nil, seconds < 9 {
            streamer.actors.advanceNPCMovement(frameTime: 0.1)
            seconds += 0.1
        }
        #expect(session.seatsLeft == 1)
        #expect(isSeen ? (4.9 ... 5.3).contains(seconds) : seconds < 0.2)
        let place = try #require(streamer.actors.npcTransform(for: Self.actor)).position
        #expect(simd_distance(place, point) < 0.01)
        #expect(session.saved == nil)
    }

    /// Both searches start the count again, also when a move waits.
    @Test func thePlannedMoveIsKeptWithACountOfZero() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        let move = try Self.planMove(streamer)
        let failures = session.saved?.count
        #expect(failures == 0)
        #expect(session.saved?.move == move)
        Self.fail(streamer, feet: SIMD3(-20, 30, 0))
        #expect(session.saved?.count == 1)
        #expect(session.saved?.move == move, "a later failure keeps the move")
    }

    /// A goal in another cell lies on no loaded triangle.
    @Test func aGoalOffTheLoadedNavmeshRunsNoSearch() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        for count in 1 ... 4 {
            Self.fail(streamer, feet: SIMD3(-20, 30, 0), goal: SIMD3(-3000, 30, 0))
            #expect(session.saved?.count == count)
        }
        #expect(Self.move(of: streamer) == nil)
    }

    @Test(arguments: ["completed", "combat", "talk"])
    func theseDropTheWaitingMove(event: String) throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        _ = try Self.planMove(streamer)
        switch event {
        case "completed": streamer.actors.movers.notePathOutcome(of: Self.actor, .completed)
        case "combat": Self.fail(streamer, isCombat: true)
        default:
            session.isTalking = true
            Self.step(streamer, seconds: 0.1)
        }
        #expect(Self.move(of: streamer) == nil)
        #expect(session.saved == nil)
    }

    /// A dead or fallen actor keeps its move, and the 5 s stand still.
    @Test func anActorOnTheGroundHoldsTheClock() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        _ = try Self.planMove(streamer)
        session.holdsStill = true
        Self.step(streamer, seconds: 8)
        #expect(Self.move(of: streamer)?.seconds == 0)
        session.holdsStill = false
        Self.step(streamer, seconds: 6)
        #expect(Self.move(of: streamer) == nil)
    }

    /// The clock goes into the save, and a load goes on with the rest of the wait.
    @Test func aLoadGoesOnWithTheWaitingMove() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        _ = try Self.planMove(streamer)
        Self.step(streamer, seconds: 2)
        streamer.actors.persistNPCMovementForSave()
        let saved = try #require(session.saved)
        #expect(abs((saved.move?.seconds ?? 0) - 2) < 0.01)

        let later = Session()
        let next = try Self.streamer(later)
        Self.load(later, saved)
        Self.step(next, seconds: 2)
        #expect(Self.move(of: next) != nil)
        Self.step(next, seconds: 1.5)
        #expect(Self.move(of: next) == nil)
        #expect(later.saved == nil)
    }

    @Test func aLoadDropsTheMovesOfTheOldSession() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        _ = try Self.planMove(streamer)
        session.saved = nil
        session.loaded = [:]
        Self.step(streamer, seconds: 0.1)
        #expect(Self.move(of: streamer) == nil)
    }

    /// An actor whose cell unloads forgets its failures; the loading screen of a load does
    /// not count, and an actor of a save that is not loaded yet keeps them.
    @Test func anUnloadedActorForgetsItsFailures() throws {
        let session = Session()
        let streamer = try Self.streamer(session)
        Self.fail(streamer)
        Self.step(streamer, seconds: 0.1)
        let absent = ReferenceKey.plugin(name: "movement.esm", objectID: 0x999)
        var ledger = streamer.npcMovementState.pathFailures
        ledger.set(PathFailureState(count: 1, place: .zero, space: nil), of: absent, in: nil)
        streamer.npcMovementState.pathFailures = ledger
        Self.step(streamer, seconds: 0.1)
        #expect(streamer.npcMovementState.pathFailures.tracked[absent] == false)
        streamer.npcMovementState.pathFailures.noteLoaded(absent)
        session.isLoading = true
        Self.step(streamer, seconds: 0.1)
        #expect(streamer.npcMovementState.pathFailures.tracked[absent] == true)
        session.isLoading = false
        Self.step(streamer, seconds: 0.1)
        #expect(streamer.npcMovementState.pathFailures.tracked[absent] == nil)
    }

    /// The triangle that holds a point: inside seen from above, whatever the height.
    @Test func aTriangleHoldsThePointsAboveAndBelowIt() throws {
        let streamer = try Self.streamer(Session())
        streamer.navigation.reconcileNavigation()
        let graph = streamer.navigationState.graph
        #expect(graph.triangle(holding: SIMD3(30, 40, 900)) != nil)
        #expect(graph.triangle(holding: SIMD3(-1, 40, 0)) == nil)
        #expect(graph.ground(under: SIMD3(30, 40, 900)) == SIMD3(30, 40, 0))
    }
}
