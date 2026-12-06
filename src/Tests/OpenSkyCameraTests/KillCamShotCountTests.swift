// A kill cam counts a shot change as a glide only when the camera really moves along the
// glide; a move shorter than the glide's minimum distance is a cut.

import Foundation
@testable import OpenSkyCamera
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct KillCamShotCountTests {
    private typealias Fixture = ESMFixture
    static let target = ReferenceKey.plugin(name: "base.esm", objectID: 0x900)

    /// A path with zoom byte 0: a shoot shot at the attacker, then a zoom-action shot at
    /// `secondLocation`. Each shot lasts 0.05 s.
    private static func world(secondLocation: UInt32) throws -> FakeRangedCinematicWorld {
        let first = Fixture.recordBytes("CAMS", formID: 0x30, fields: [
            ("DATA", Fixture.u32(0, 0, 2, 0) + Fixture.f32(1, 1, 0.5, 0.05, 0.05, 0, 0))
        ])
        let second = Fixture.recordBytes("CAMS", formID: 0x31, fields: [
            ("DATA", Fixture.u32(3, secondLocation, 2, 0) + Fixture.f32(1, 1, 0.5, 5, 1, 0, 0))
        ])
        let path = Fixture.recordBytes("CPTH", formID: 0x40, fields: [
            ("EDID", Fixture.zstring("Glides")), ("ANAM", Fixture.u32(0, 0)),
            ("DATA", Fixture.u8(0)), ("SNAM", Fixture.u32(0x30)), ("SNAM", Fixture.u32(0x31))
        ])
        let world = FakeRangedCinematicWorld()
        world.cameraPaths = try CameraPathStore(plugins: [
            ("Base.esm", Fixture.plugin(records: [first, second, path]))
        ])
        world.anchors[.player] = CinematicAnchor(position: .zero, yaw: 0)
        world.anchors[target] = CinematicAnchor(position: SIMD3(900, 0, 0), yaw: .pi)
        return world
    }

    private static func playToSecondShot(_ world: FakeRangedCinematicWorld)
        -> CinematicCameraCoordinator
    {
        let camera = CinematicCameraCoordinator(world: world)
        camera.playKillCam(attacker: .player, target: target, remainingHostiles: 0, force: true)
        _ = camera.tick(realSeconds: 0.01)
        _ = camera.tick(realSeconds: 0.06)
        return camera
    }

    @Test func aLongMoveGlides() throws {
        let camera = try Self.playToSecondShot(Self.world(secondLocation: 2))
        #expect(camera.player?.stageIndex == 1)
        #expect(camera.shotGlides == 1)
        #expect(camera.shotCuts == 0)
    }

    /// The zoom byte asks for a glide, but the eye stays within the minimum distance, so
    /// the camera cuts, as almost every vanilla glide does.
    @Test func aShortMoveCuts() throws {
        let camera = try Self.playToSecondShot(Self.world(secondLocation: 0))
        #expect(camera.player?.stageIndex == 1)
        #expect(camera.shotGlides == 0)
        #expect(camera.shotCuts == 1)
    }
}
