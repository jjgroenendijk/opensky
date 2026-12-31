// The start-moving animation a walker picks from its Path Start idles: the clip whose end
// lies nearest the path, when it fits.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct NPCStartMoveChoiceTests {
    /// Faces +Y, so a clip's forward travel runs along the world's +Y.
    private static let walker = NPCStartMoveWalker(
        position: .zero, yaw: .pi / 2, deceleration: 0, goalSpeed: 0
    )

    private static func clip(
        _ event: String, travel: SIMD2<Float>, turn: Float, endSpeed: Float = 0
    ) -> NPCPathClip {
        PathClipFixture.clip(event, travel: travel, turn: turn, endSpeed: endSpeed)
    }

    /// A path that turns left: a clip that turns left and ends on it beats one that ends
    /// farther away, and one that turns right does not fit.
    @Test func theClipEndingNearestThePathWins() {
        let path: [SIMD2<Float>] = [SIMD2(-100, 50), SIMD2(-400, 50)]
        let near = Self.clip("NearLeft", travel: SIMD2(-90, 50), turn: 1.2)
        let far = Self.clip("FarLeft", travel: SIMD2(-40, 90), turn: 1.2)
        let right = Self.clip("Right", travel: SIMD2(-100, 50), turn: -1.2)
        let chosen = NPCStartMoveChoice.choose([far, right, near], walker: Self.walker, path: path)
        #expect(chosen?.event == "NearLeft")
    }

    /// The best clip travels farther than the path is long: the walker turns in place, and
    /// no other clip is tried.
    @Test func aClipLongerThanThePathLeftTurnsInPlace() {
        let path: [SIMD2<Float>] = [SIMD2(-30, 10)]
        // Ends 3.2 units from the path's end, but travels 34.8 on a path 31.6 long.
        let long = Self.clip("Long", travel: SIMD2(-33, 11), turn: 1)
        let short = Self.clip("Short", travel: SIMD2(-5, 8), turn: 1)
        #expect(NPCStartMoveChoice.choose([long, short], walker: Self.walker, path: path) == nil)
        #expect(NPCStartMoveChoice.choose([short], walker: Self.walker, path: path)?
            .event == "Short")
    }

    /// The path point must lie less than twice the clip's travel along the path.
    @Test func aPathPointTooFarAlongDoesNotFit() throws {
        let path: [SIMD2<Float>] = [SIMD2(0, -300), SIMD2(-100, -300), SIMD2(-100, 60)]
        let clip = Self.clip("Short", travel: SIMD2(-90, 50), turn: 0.5)
        let closest = try #require(
            NPCStartMoveChoice.closestPoint(to: SIMD2(-90, 50), on: [.zero] + path)
        )
        #expect(abs(closest.along - 750) < 1e-3)
        #expect(NPCStartMoveChoice.choose([clip], walker: Self.walker, path: path) == nil)
    }

    /// With a deceleration of 5 or more, a clip must end slow enough to stop in the path left.
    @Test func aFastEndingClipMustStopWithinThePath() {
        let path: [SIMD2<Float>] = [SIMD2(-50, 50), SIMD2(-200, 50)]
        var walker = Self.walker
        walker.deceleration = 10
        let fast = Self.clip("Fast", travel: SIMD2(-50, 50), turn: 1, endSpeed: 200)
        let slow = Self.clip("Slow", travel: SIMD2(-50, 50), turn: 1, endSpeed: 50)
        // (0.8 × 200)² = 25600 ≥ 2 × 10 × (220.7 − 70.7) = 3000; (0.8 × 50)² = 1600 fits.
        #expect(NPCStartMoveChoice.choose([fast], walker: walker, path: path) == nil)
        #expect(NPCStartMoveChoice.choose([slow], walker: walker, path: path)?.event == "Slow")
    }
}

@MainActor
struct NPCStartMovePlayTests {
    private static let actor = ReferenceKey.plugin(name: "movement.esm", objectID: 1)
    /// Ends on the path below, 103 units along it.
    private static let left = PathClipFixture.clip(
        "NPCTurnToWalkLeft90", travel: SIMD2(-90, 50), turn: 1.2, seconds: 0.5
    )

    /// Heading 0 faces +Y; the path turns left, as in the choice test above.
    private static func mover() -> NPCMover {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(-100, 50, 0), SIMD3(-400, 50, 0)], target: SIMD3(-400, 50, 0)
        )
        var mover = NPCMover(start: NPCMoveStart(
            actor: actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        ))
        mover.startTurn = .unchecked
        return mover
    }

    /// The walker stands while its clips load. The chosen clip then carries it onto its path,
    /// and the walk goes on with the speed the clip ends at.
    @Test func theChosenClipCarriesTheWalkerOntoItsPath() {
        var mover = Self.mover()
        let clips = FakePathClips()
        clips.startClips = nil
        var world = NPCMovementRuntimeTests.world()
        world.pathClips = clips.hooks
        _ = mover.advance(by: 0.1, world: world)
        #expect(mover.readout.startMove == nil)
        #expect(mover.controller.feetPosition == .zero)
        clips.startClips = [Self.left]
        let goal = mover.follower.place(after: simd_length(Self.left.track.travel))
        _ = mover.advance(by: 0.1, world: world)
        #expect(clips.played == ["NPCTurnToWalkLeft90"])
        // The conditions read the leg to the first waypoint and the walk speed.
        #expect(clips.asked.count == 2)
        #expect(clips.asked.allSatisfy { $0.pathingCheck?.targetSpeed ?? 0 > 0 })
        #expect(clips.asked.allSatisfy { ($0.pathingCheck?.pathDirection.x ?? 0) < 0 })
        #expect(mover.readout.startMove == "played NPCTurnToWalkLeft90")
        #expect(mover.usesClipSet)
        for _ in 0 ..< 5 {
            #expect(mover.playsStartClip)
            let outcome = mover.advance(by: 0.1, world: world)
            #expect(outcome.emissions.drive?.intent == .still)
        }
        #expect(!mover.playsStartClip)
        #expect(!mover.usesClipSet)
        let feet = mover.controller.feetPosition
        #expect(simd_distance(SIMD2(feet.x, feet.y), SIMD2(goal.point.x, goal.point.y)) < 1)
        #expect(abs(remainder(
            mover.yaw - atan2(goal.direction.y, goal.direction.x), 2 * .pi
        )) < 0.01)
        #expect(mover.raceRamp.speed > 50)
        _ = mover.advance(by: 0.1, world: world)
        #expect(mover.controller.feetPosition.x < feet.x - 5, "the walk goes on")
        #expect(clips.played.count == 1)
    }

    /// Without a fitting clip the walker turns in place; when the graph refuses its event it
    /// walks at once. The read says why.
    @Test func aWalkerThatPlaysNoStartMoveSaysWhy() {
        let right = PathClipFixture.clip("Right", travel: SIMD2(90, 50), turn: -1.2)
        let refused: [([NPCPathClip], String)] = [
            ([], "no clips"), ([right], "none of 1 fits"),
            ([Self.left], "no clip set for NPCTurnToWalkLeft90"),
            ([Self.left], "graph refused NPCTurnToWalkLeft90")
        ]
        for (found, report) in refused {
            var mover = Self.mover()
            let clips = FakePathClips()
            clips.startClips = found
            clips.takes = false
            clips.set = report.hasPrefix("no clip set") ? .missing : .ready
            var world = NPCMovementRuntimeTests.world()
            world.pathClips = clips.hooks
            let step = mover.startMoveStep(frameTime: 0.1, world: world)
            #expect(step == nil)
            #expect(mover.readout.startMove == report)
            let isRefusal = report.hasPrefix("graph refused")
            #expect(mover.startTurn == (isRefusal ? .done : .unchecked))
        }
    }

    /// The walker stands until the clip set of the chosen idle is loaded, and lets it go
    /// once the clip is over.
    @Test func aWalkerWaitsForTheClipSetOfItsStartMove() {
        var runtime = NPCMovementRuntime()
        runtime.movers[Self.actor] = Self.mover()
        let clips = FakePathClips()
        clips.startClips = [Self.left]
        clips.set = .loading
        var world = NPCMovementRuntimeTests.world()
        world.pathClips = clips.hooks
        for _ in 0 ..< 5 {
            runtime.advance(by: 1, world: world)
        }
        #expect(runtime.movers[Self.actor]?.controller.feetPosition == .zero)
        #expect(clips.asked.count == 1, "the choice stands while its clips load")
        #expect((clips.played.count, clips.releases) == (0, 0))
        clips.set = .ready
        runtime.advance(by: 0.1, world: world)
        #expect((clips.played.count, clips.releases) == (1, 0))
        runtime.advance(by: 0.5, world: world)
        #expect(clips.releases == 1)
    }
}
