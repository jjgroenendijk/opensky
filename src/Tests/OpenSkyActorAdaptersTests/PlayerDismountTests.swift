// The player's dismount at the session's ports: the room beside the mount, the place of the
// body bone, and the commands of a refused or a sudden end.

import OpenSkyActorAdapters
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct PlayerDismountTests {
    private let host = ActorHost()
    private let session = FakeGameSessionPort()
    private let mounts: MountWorldAdapter
    private static let horse = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    init() {
        let capsule = PlayerCapsule.standard
        session.walkController.capsuleValue = capsule
        session.walkController.feetPosition = SIMD3(0, 0, 100)
        host.fakeMounts.settings = .vanilla
        host.gameSession = session
        mounts = MountWorldAdapter(game: host, stage: nil)
    }

    private func setLand(_ height: Float) {
        session.motion.terrainSampler = { _ in
            TerrainGroundSample(height: height, normal: SIMD3(0, 0, 1))
        }
    }

    private func setBody(at root: SIMD3<Float>, bone: SIMD3<Float>) {
        let body = FakePlayerBodyPort()
        body.transform = MatrixMath.translation(root)
        body.animation.animatedBonesByName = ["NPC COM [COM ]": MatrixMath.translation(bone)]
        session.rigs.playerBody = body
    }

    @Test func aWallBesideTheHorseLeavesNoRoom() {
        let place = SIMD3<Float>(-113, 0, 65)
        #expect(mounts.hasRoomToGetOff(at: place))
        let centre = SIMD3<Float>(-85, 0, 100)
        let extents = SIMD3<Float>(5, 200, 200)
        let wall = StaticCollisionShape(
            reference: FormID(0x10), transform: MatrixMath.translation(centre),
            geometry: .box(halfExtents: extents),
            bounds: ModelBounds(min: centre - extents, max: centre + extents)
        )
        session.motion.collisionQuery = { _ in [wall] }
        #expect(!mounts.hasRoomToGetOff(at: place))
        host.gameSession = nil
        #expect(mounts.hasRoomToGetOff(at: place), "no session has no walls")
    }

    @Test func theRiderStandsAtItsBodyBone() {
        #expect(mounts.placeOfRider(offFlyingMount: false) == nil, "it has no body")
        setBody(at: SIMD3(1000, 0, 50), bone: SIMD3(-112, 4, 70))
        #expect(mounts.placeOfRider(offFlyingMount: false) == SIMD3(888, 4, 50))
        setLand(20)
        #expect(mounts.placeOfRider(offFlyingMount: false) == SIMD3(888, 4, 50))
        #expect(mounts.placeOfRider(offFlyingMount: true) == SIMD3(888, 4, 50))
        setLand(60)
        #expect(mounts.placeOfRider(offFlyingMount: false) == SIMD3(888, 4, 60))
        #expect(mounts.placeOfRider(offFlyingMount: true) == SIMD3(888, 4, 90))
    }

    /// The view follows the saddle only while the rider changes its seat.
    @Test func theViewStaysOnTheSaddle() {
        let drive = FakePlayerMountDrivePort()
        drive.mountValue = Self.horse
        host.fakeMounts.drive = drive
        host.fakeMounts.phaseValue = .riding
        host.fakeVehicleWorld.vehicleHasBoneResult = true
        host.fakeVehicleWorld.placeResult = SIMD3(5, 6, 180)
        #expect(mounts.viewAnchor == nil)
        host.fakeMounts.phaseValue = .dismounting(elapsed: 0.5)
        #expect(mounts.viewAnchor == SIMD3(5, 6, 180))
        #expect(host.fakeVehicleWorld.placeCalls.map(\.key) == [Self.horse])
        host.fakeVehicleWorld.vehicleHasBoneResult = false
        #expect(mounts.viewAnchor == nil, "the mount has no saddle")
    }

    @Test func aRefusalSoundsAndAScriptHearsNo() {
        let director = FakeWorldAudioSoundDirectorPort()
        host.fakeAudio.soundDirector = director
        host.fakeMounts.dismountResult = [.refuseDismount]
        #expect(!mounts.dismount(.player))
        #expect(director.playInterfaceSoundCalls.isEmpty, "no records name a sound")
        host.fakeMounts.dismountResult = [.raiseOnPlayer("HorseExit")]
        #expect(mounts.dismount(.player))
        #expect(!mounts.riderTakes("HorseExit"), "the player has no graph")
    }

    @Test func theRiderOfADeadMountCollapses() {
        host.fakeRagdoll.collapseResult = true
        mounts.run([.putWeaponAway, .dropRider])
        #expect(host.fakeRagdoll.collapseCalls.map(\.key) == [.player])
    }
}
