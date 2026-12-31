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
    ) -> NPCStartMoveClip {
        NPCStartMoveClip(
            event: event, travel: travel, turn: turn, endSpeed: endSpeed, seconds: 1
        )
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

    /// The walker waits while its clips load, then plays the one that fits and reports it.
    @Test func aWalkerPlaysTheChosenStartMoveAndReportsIt() {
        // Heading 0 faces +Y; the path turns left, as in the choice test above.
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(-100, 50, 0), SIMD3(-400, 50, 0)], target: SIMD3(-400, 50, 0)
        )
        var mover = NPCMover(start: NPCMoveStart(
            actor: Self.actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        ))
        mover.startTurn = .unchecked
        var loaded = false
        var played: [String] = []
        var asked: [PathingCheckValues?] = []
        var world = NPCMovementRuntimeTests.world()
        world.startMoves = NPCStartMoveHooks(
            clips: { _, motion in
                asked.append(motion.pathingCheck)
                return loaded ? [NPCStartMoveClip(
                    event: "NPCTurnToWalkLeft90", travel: SIMD2(-90, 50), turn: 1.2,
                    endSpeed: 0, seconds: 0.5
                )] : nil
            },
            play: { _, event in played.append(event)
                return true
            }
        )
        let waits = mover.holdsForStartMove(frameTime: 0.1, world: world)
        #expect(waits)
        #expect(mover.readout.startMove == nil)
        loaded = true
        let plays = mover.holdsForStartMove(frameTime: 0.1, world: world)
        #expect(plays)
        #expect(played == ["NPCTurnToWalkLeft90"])
        // The conditions read the leg to the first waypoint and the walk speed.
        #expect(asked.count == 2)
        #expect(asked.allSatisfy { $0?.targetSpeed ?? 0 > 0 })
        #expect(asked.allSatisfy { ($0?.pathDirection.x ?? 0) < 0 })
        #expect(mover.readout.startMove == "played NPCTurnToWalkLeft90")
        let holds = mover.holdsForStartMove(frameTime: 0.1, world: world)
        #expect(holds)
        let ends = mover.holdsForStartMove(frameTime: 0.5, world: world)
        #expect(!ends)
    }

    /// Without a fitting clip, or when the graph refuses its event, the walker goes on to
    /// turn in place, and the read says why.
    @Test func aWalkerThatPlaysNoStartMoveSaysWhy() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(-100, 50, 0), SIMD3(-400, 50, 0)], target: SIMD3(-400, 50, 0)
        )
        let start = NPCMoveStart(
            actor: Self.actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        )
        let left = NPCStartMoveClip(
            event: "Left", travel: SIMD2(-90, 50), turn: 1.2, endSpeed: 0, seconds: 0.5
        )
        let right = NPCStartMoveClip(
            event: "Right", travel: SIMD2(90, 50), turn: -1.2, endSpeed: 0, seconds: 0.5
        )
        let refused: [([NPCStartMoveClip], String)] = [
            ([], "no clips"), ([right], "none of 1 fits"), ([left], "no clip set for Left"),
            ([left], "graph refused Left")
        ]
        for (clips, report) in refused {
            let takes = report != "graph refused Left"
            var mover = NPCMover(start: start)
            mover.startTurn = .unchecked
            var world = NPCMovementRuntimeTests.world()
            let set = report.hasPrefix("no clip set") ? NPCStartMoveSet.missing : .ready
            world.startMoves = NPCStartMoveHooks(
                clips: { _, _ in clips }, prepare: { _, _ in set }, play: { _, _ in takes }
            )
            let holds = mover.holdsForStartMove(frameTime: 0.1, world: world)
            #expect(!holds)
            #expect(mover.readout.startMove == report)
            #expect(mover.startTurn == (takes ? .unchecked : .done), "a refusal skips the turn")
        }
    }

    /// The walker stands until the clip set of the chosen idle is loaded, and lets it go after.
    @Test func aWalkerWaitsForTheClipSetOfItsStartMove() {
        let path = NPCMovementRuntimeTests.path(
            waypoints: [SIMD3(-100, 50, 0), SIMD3(-400, 50, 0)], target: SIMD3(-400, 50, 0)
        )
        var mover = NPCMover(start: NPCMoveStart(
            actor: Self.actor, formID: FormID(1),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, capsule: .standard, configuration: .synthetic, path: path
        ))
        mover.startTurn = .unchecked
        var set = NPCStartMoveSet.loading
        var (choices, releases, plays) = (0, 0, 0)
        var world = NPCMovementRuntimeTests.world()
        world.startMoves = NPCStartMoveHooks(
            clips: { _, _ in
                choices += 1
                return [NPCStartMoveClip(
                    event: "Left", travel: SIMD2(-90, 50), turn: 1.2, endSpeed: 0, seconds: 0.5
                )]
            },
            prepare: { _, _ in set }, release: { _ in releases += 1 },
            play: { _, _ in
                plays += 1
                return true
            }
        )
        for _ in 0 ..< 5 {
            let waits = mover.holdsForStartMove(frameTime: 1, world: world)
            #expect(waits)
        }
        #expect((choices, plays) == (1, 0), "the choice stands while its clips load")
        set = .ready
        let starts = mover.holdsForStartMove(frameTime: 1, world: world)
        #expect(starts)
        #expect((plays, releases) == (1, 0))
        let holds = mover.holdsForStartMove(frameTime: 1, world: world)
        #expect(!holds)
        #expect(releases == 1)
    }
}
