// The ground tilt of a walking actor: a horse leans by its probe rays, and the tilt is held
// 5 seconds after the actor last moved or turned (docs/skyrim/actors/actor-tilt.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct NPCMoverTiltTests {
    private static let horse = SIMD3<Float>(31.82, 103.29, 84.52)
    private static let actor = ReferenceKey.plugin(name: "tilt.esm", objectID: 1)
    private static let frame: Float = 1.0 / 60
    /// A frame of 0.1 s or more moves the whole way to the target: min(1, 10 × 0.1).
    private static let settle: Float = 0.1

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
        mover.tiltHold.seconds = GroundTilt.holdSeconds
        mover.updateTilt(frameTime: Self.settle, world: Self.slope(rise))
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
        mover.tiltHold.seconds = GroundTilt.holdSeconds
        mover.updateTilt(frameTime: Self.settle, world: world)
        // The front and back probes stand 142.9 units apart.
        #expect(abs(mover.tilt.pitch - atanf(-25 / 142.94)) < 1e-3)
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
        let heights = mover.controller.probeHeights(
            shape, yaw: 0, probes: GroundTiltProbes(
                scale: 1, sampleGround: world.sampleGround, collisionQuery: world.collisionQuery
            )
        )
        #expect(heights.front == GroundTilt.probeRise - GroundTilt.probeDepth)
        #expect(heights.back == 0)
    }

    /// Standing still and facing one way for 5 seconds holds the tilt, even when the ground
    /// under the actor changes. Moving again restarts the hold.
    @Test func theTiltIsHeldFiveSecondsAfterTheActorStops() {
        var mover = Self.horseMover()
        mover.tiltHold.seconds = GroundTilt.holdSeconds
        // The probes turn with the body, so the lean settles over a few updates.
        for _ in 0 ..< 60 {
            mover.updateTilt(frameTime: Self.settle, world: Self.slope(0.3))
        }
        let leaning = mover.tilt
        #expect(leaning.pitch < 0)
        #expect(mover.tiltHold.seconds == 0)
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0))
        #expect(mover.tilt == leaning)
        mover.lastStep = NPCMoveStepReadout()
        mover.lastStep?.wanted = SIMD2(2, 0)
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0))
        #expect(mover.tiltHold.seconds == GroundTilt.holdSeconds)
        #expect(abs(mover.tilt.pitch) < abs(leaning.pitch))
    }

    @Test func aTurnRestartsTheHold() {
        var mover = Self.horseMover()
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0.3))
        mover.tiltHold.seconds = 0
        mover.yaw = 0.5
        mover.updateTilt(frameTime: Self.frame, world: Self.slope(0.3))
        #expect(mover.tiltHold.seconds == GroundTilt.holdSeconds)
    }
}

extension NPCMoverTiltTests {
    /// A grounded walker 3,000 units off and out of view takes 30% of the navmesh tilt each
    /// update; seen at that distance it uses its own probes.
    @Test func aFarWalkerOutOfViewTakesItsTiltFromTheNavmesh() {
        var mover = Self.horseMover()
        mover.controller.isGrounded = true
        var world = Self.slope(0)
        world.viewer = SIMD3(-3000, 0, 0)
        world.viewerForward = SIMD3(-1, 0, 0)
        let normal = simd_normalize(SIMD3<Float>(-0.3, 0, 1))
        world.navmeshNormal = { _ in normal }
        mover.updateTilt(frameTime: Self.frame, world: world)
        let target = GroundTilt.target(normal: normal, yaw: 0, frontBack: true, leftRight: false)
        #expect(abs(mover.tilt.pitch - target.pitch * GroundTilt.farShare) < 1e-5)
        #expect(mover.tiltHold.seconds == GroundTilt.holdSeconds)
        world.viewerForward = SIMD3(1, 0, 0)
        let before = mover.tilt
        mover.tiltHold.seconds = 0
        mover.updateTilt(frameTime: Self.frame, world: world)
        #expect(mover.tilt == before)
    }
}

/// The far rule's distances and view cone, and a step contact on the probes.
struct GroundTiltFarRuleTests {
    @Test func aWalkerIsFarBeyond4096SeenOr2048Unseen() {
        #expect(!GroundTilt.isFar(distance: 3000, seen: true))
        #expect(GroundTilt.isFar(distance: 4097, seen: true))
        #expect(GroundTilt.isFar(distance: 2049, seen: false))
        #expect(!GroundTilt.isFar(distance: 2000, seen: false))
    }

    @Test func theViewConeIs55DegreesEachSide() {
        let viewer = SIMD3<Float>(0, 0, 0)
        #expect(GroundTilt.isInView(SIMD3(100, 100, 0), viewer: viewer, forward: SIMD3(1, 0, 0)))
        #expect(!GroundTilt.isInView(SIMD3(0, 100, 0), viewer: viewer, forward: SIMD3(1, 0, 0)))
        #expect(GroundTilt.isInView(SIMD3(-5, 0, 0), viewer: viewer, forward: nil))
        #expect(GroundTilt.isInView(viewer, viewer: viewer, forward: SIMD3(1, 0, 0)))
    }

    @Test func aFarWalkerMovesOnlyItsFlaggedAxes() {
        var tilt = GroundTilt()
        var target = GroundTilt()
        target.pitch = 0.2
        target.roll = 0.1
        tilt.approachFar(target, frontBack: true, leftRight: false)
        #expect(abs(tilt.pitch - 0.06) < 1e-6)
        #expect(tilt.roll == 0)
        tilt.approachFar(target, frontBack: false, leftRight: true)
        #expect(abs(tilt.roll - 0.03) < 1e-6)
    }

    @Test func aStepContactSetsTheNearerProbes() {
        var heights = LongBodyProbeHeights(front: 0, back: 0, left: 0, right: 0)
        let axes = (forward: SIMD3<Float>(1, 0, 0), right: SIMD3<Float>(0, -1, 0))
        heights.setStep(SIMD3(50, -10, 20), feet: .zero, axes: axes)
        #expect(heights == LongBodyProbeHeights(front: 20, back: 0, left: 0, right: 20))
        heights.setStep(SIMD3(-50, 10, 7), feet: .zero, axes: axes)
        #expect(heights == LongBodyProbeHeights(front: 20, back: 7, left: 7, right: 20))
    }
}
