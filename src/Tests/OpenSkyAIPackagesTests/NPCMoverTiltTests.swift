// The ground tilt of a walking actor: a horse leans by its probe rays, and the tilt is held
// 5 seconds after the actor last moved or turned (docs/skyrim/actors/actor-tilt.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverTiltTests {
    private static let horse = SIMD3<Float>(31.82, 103.29, 84.52)
    private static let actor = ReferenceKey.plugin(name: "tilt.esm", objectID: 1)
    private static let frame: Float = 1.0 / 60

    /// A horse at the origin facing +x, its race leaning front and back.
    private static func horseMover() -> NPCMover {
        var start = NPCMovementRuntimeTests.start(
            actor: actor,
            path: NPCMovementRuntimeTests.path(
                waypoints: [SIMD3(2000, 0, 0)], target: SIMD3(2000, 0, 0)
            ),
            at: .zero
        )
        start.longBody = LongBodyShape(halfExtents: horse)
        var mover = NPCMover(start: start)
        mover.yaw = 0
        mover.movementSpeeds.tiltsFrontBack = true
        return mover
    }

    /// Terrain that rises `rise` units for every unit towards +x.
    private static func slope(_ rise: Float) -> NPCMovementWorld {
        NPCMovementWorld(
            sampleGround: { spot in
                TerrainGroundSample(
                    height: spot.x * rise, normal: simd_normalize(SIMD3(-rise, 0, 1))
                )
            },
            collisionQuery: { _ in [] },
            repath: { _ in .miss(.disconnected) },
            cellAt: { _ in .exterior(CellCoordinate(x: 0, y: 0)) }
        )
    }

    @Test func aHorseLeansByTheGroundUnderItsEndsOnASmoothRoad() throws {
        var mover = Self.horseMover()
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let rise: Float = tan(0.349)
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(rise))
        let expected = atan(-(2 * shape.endOffset * rise) / (2 * shape.endOffset))
        #expect(abs(mover.tilt.pitch - expected) < 0.0175)
        #expect(mover.tilt.roll == 0)
    }

    /// The front probe stands over a 25-unit step: the horse leans towards the stair.
    @Test func aHorseWithItsFrontOnAStairLeansTowardsIt() {
        var mover = Self.horseMover()
        let world = NPCMovementWorld(
            sampleGround: { spot in
                TerrainGroundSample(height: spot.x > 30 ? 25 : 0, normal: SIMD3(0, 0, 1))
            },
            collisionQuery: { _ in [] },
            repath: { _ in .miss(.disconnected) },
            cellAt: { _ in .exterior(CellCoordinate(x: 0, y: 0)) }
        )
        mover.updateTilt(frameTime: Self.frame, world: world)
        #expect(mover.tilt.pitch < -0.15)
    }

    /// A probe that finds nothing within 175 units uses the end of its ray.
    @Test func aProbeOverADropUsesTheEndOfItsRay() throws {
        let mover = Self.horseMover()
        let world = NPCMovementWorld(
            sampleGround: { spot in
                TerrainGroundSample(height: spot.x > 30 ? -1000 : 0, normal: SIMD3(0, 0, 1))
            },
            collisionQuery: { _ in [] },
            repath: { _ in .miss(.disconnected) },
            cellAt: { _ in .exterior(CellCoordinate(x: 0, y: 0)) }
        )
        let shape = try #require(LongBodyShape(halfExtents: Self.horse))
        let heights = mover.probeHeights(shape, world: world)
        #expect(heights.front == GroundTilt.probeRise - GroundTilt.probeDepth)
        #expect(heights.back == 0)
    }

    /// Standing still and facing one way for 5 seconds holds the tilt, even when the ground
    /// under the actor changes. Moving again restarts the hold.
    @Test func theTiltIsHeldFiveSecondsAfterTheActorStops() {
        var mover = Self.horseMover()
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0.3))
        let leaning = mover.tilt
        #expect(leaning.pitch < 0)
        mover.tiltHoldSeconds = GroundTilt.holdSeconds
        for _ in 0 ..< 60 {
            mover.updateTilt(frameTime: 0.1, world: Self.slope(0.3))
        }
        #expect(mover.tiltHoldSeconds == 0)
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0))
        #expect(mover.tilt == leaning)
        mover.lastStep = NPCMoveStepReadout()
        mover.lastStep?.wanted = SIMD2(2, 0)
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0))
        #expect(mover.tiltHoldSeconds == GroundTilt.holdSeconds)
        #expect(abs(mover.tilt.pitch) < abs(leaning.pitch))
    }

    @Test func aTurnRestartsTheHold() {
        var mover = Self.horseMover()
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0.3))
        mover.tiltHoldSeconds = 0
        mover.yaw = 0.5
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0.3))
        #expect(mover.tiltHoldSeconds == GroundTilt.holdSeconds)
    }
}
