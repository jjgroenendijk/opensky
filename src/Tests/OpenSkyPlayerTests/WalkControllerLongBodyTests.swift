// A long body on the ground: its end capsules carry it, it climbs what its step probe clears,
// and its lean comes from four probes (docs/skyrim/physics/character-shapes.md#long-bodies).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct WalkControllerLongBodyTests {
    private static let bound = SIMD3<Float>(31.82, 103.29, 84.52)
    private static func level(_: SIMD2<Float>) -> TerrainGroundSample? {
        TerrainGroundSample(height: 0, normal: SIMD3(0, 0, 1))
    }

    private static func horse(at feet: SIMD3<Float> = .zero) -> WalkController {
        WalkController(
            feet: feet, shape: ActorBodyShape(halfExtents: bound, sizing: .creature, scale: 1),
            configuration: .synthetic
        )
    }

    private static func walk(
        _ horse: inout WalkController, steps: Int = 240,
        ground: WalkController.GroundSampler = { _ in nil },
        query: WalkController.CollisionQuery = { _ in [] }
    ) {
        var camera = FreeFlyCamera(position: horse.cameraPosition, yaw: 0, pitch: 0)
        WalkControllerSlopeTests.walk(
            &horse, camera: &camera, forward: 1, steps: steps, ground: ground, query: query
        )
    }

    /// The end capsules reach 1 unit below the feet.
    @Test func onLevelLandTheEndsCarryTheBody() {
        var horse = Self.horse()
        #expect(horse.longBody != nil)
        #expect(horse.feetPosition == .zero)
        Self.walk(&horse, steps: 60, ground: Self.level)
        #expect(horse.isGrounded)
        #expect(abs(horse.feetPosition.z - 1) < 0.1)
        #expect(horse.feetPosition.x > 50)
        #expect(horse.groundNormal == SIMD3(0, 0, 1))
    }

    /// A level body on a slope stands on its uphill end alone.
    @Test func theHigherEndRestsOnTheLand() throws {
        let rise: Float = 0.3
        let normal = simd_normalize(SIMD3<Float>(-rise, 0, 1))
        let land: WalkController.GroundSampler = { spot in
            TerrainGroundSample(height: spot.x * rise, normal: normal)
        }
        let parts = Self.horse().collider(yaw: 0).parts
        let sample = try #require(WalkController.supporting(parts, on: land)(.zero))
        let expected = 63.47 * rise + 52.7 / normal.z - 51.7
        #expect(abs(sample.height - expected) < 0.05)
        #expect(simd_distance(sample.normal, normal) < 1e-5)
        #expect(WalkController.supporting(parts) { _ in nil }(.zero) == nil)
        // An upright body stands on the land under its axis.
        let upright = CapsuleWorldCollider(capsule: .standard).parts
        #expect(WalkController.supporting(upright, on: land)(SIMD2(10, 0))?.height == 3)
    }

    /// The probe is 62.8 units up: a 40-unit block is climbed, and a 130-unit one stops it.
    @Test(arguments: [(40, true), (130, false)] as [(Float, Bool)])
    func aHorseClimbsWhatItsProbeClears(height: Float, climbs: Bool) {
        var horse = Self.horse(at: SIMD3(0, 0, 1))
        let query = DynamicBodyScene.query([
            DynamicBodyScene.floor(extent: 2000),
            DynamicBodyScene.box(
                center: SIMD3(700, 0, height / 2), half: SIMD3(400, 400, height / 2)
            )
        ])
        Self.walk(&horse, steps: 200, query: query)
        #expect((horse.feetPosition.x > 300) == climbs, "\(horse.feetPosition)")
        #expect((horse.feetPosition.z > height - 5) == climbs, "\(horse.feetPosition)")
    }

    /// The probes stand 71.47 units from the centre, so the span is 142.9 units.
    @Test func theLeanComesFromTheFourProbes() {
        let horse = Self.horse()
        let land: WalkController.GroundSampler = { spot in
            TerrainGroundSample(height: spot.x > 30 ? 20 : 0, normal: SIMD3(0, 0, 1))
        }
        let probes = GroundTiltProbes(
            scale: 1, sampleGround: land, collisionQuery: { _ in [] }
        )
        let tilt = horse.groundTilt(
            yaw: 0, flags: GroundTiltFlags(frontBack: true), probes: probes
        )
        #expect(abs(tilt.pitch - atanf(-20 / 142.94)) < 1e-3)
        #expect(tilt.roll == 0)
        let upright = WalkController(cameraPosition: .zero)
        #expect(upright.groundTilt(
            yaw: 0, flags: GroundTiltFlags(frontBack: true), probes: probes
        ) == GroundTilt(), "nothing holds it up")
    }

    @Test func theHoldRunsFiveSecondsAfterTheLastMoveOrTurn() {
        var hold = GroundTiltHold()
        hold.note(yaw: 0, wantedSpeed: 0, isMoving: false, frameTime: 1)
        #expect(hold.seconds == 0)
        hold.note(yaw: 0, wantedSpeed: 1, isMoving: false, frameTime: 1)
        #expect(hold.seconds == GroundTilt.holdSeconds)
        hold.note(yaw: 0, wantedSpeed: 0, isMoving: false, frameTime: 1)
        #expect(hold.seconds == GroundTilt.holdSeconds - 1)
        hold.note(yaw: 0.1, wantedSpeed: 0, isMoving: false, frameTime: 1)
        #expect(hold.seconds == GroundTilt.holdSeconds)
    }
}
