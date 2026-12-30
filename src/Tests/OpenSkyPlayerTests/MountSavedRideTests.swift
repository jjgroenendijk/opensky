// The player's ride goes into a save and comes back with no clip.

import OpenSkyFormatsESM
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class FakeSavedMountWorld: MountWorld {
    static let mount = ReferenceKey.generated(300)
    var takesRide = true

    func isCellLoaded(at _: SIMD3<Float>) -> Bool {
        true
    }

    func isActorFlying(_: ReferenceKey) -> Bool {
        false
    }

    func mountCandidate(_: ReferenceKey) -> MountCandidate? {
        var candidate = MountCandidate()
        candidate.saddleBone = "SaddleBone"
        candidate.hasHorseKeyword = true
        return candidate
    }

    func takeMount(_ key: ReferenceKey, kind: MountKind, saddleBone: String)
        -> PlayerMountDriveStart?
    {
        PlayerMountDriveStart(
            mount: key, kind: kind, saddleBone: saddleBone, feet: SIMD3(0, 0, 900), yaw: 0,
            graph: nil, pose: SkinnedPoseBuffer(), configuration: .synthetic
        )
    }

    func dismountOffset(of _: ReferenceKey) -> SIMD3<Float> {
        .zero
    }

    func hasRoomToGetOff(at _: SIMD3<Float>) -> Bool {
        true
    }

    func riderTakes(_: String) -> Bool {
        takesRide
    }

    func lockCandidates() -> [ReferenceKey] {
        []
    }

    func switchCandidates() -> [ReferenceKey] {
        []
    }

    func allowsFlyingMountLandingRequests() -> Bool {
        true
    }

    func livingActorFeet(_: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    func mountEngineEvent(_ name: String, from _: ReferenceKey) -> String? {
        name
    }
}

@MainActor
struct MountSavedRideTests {
    private static let mount = FakeSavedMountWorld.mount
    private let world = FakeSavedMountWorld()

    @Test func aHorseRideComesBackWithNoClipAndNoTheft() {
        let mounts = MountCoordinator(world: world)
        #expect(mounts.savedRide() == nil)
        let ride = SavedRide(carrier: Self.mount)
        #expect(mounts.resume(ride, on: .horse, saddleBone: "SaddleBone", isStolen: true) == [
            .raiseOnPlayer("HorseEnterInstant"), .seatPlayer(Self.mount, bone: "SaddleBone")
        ])
        #expect(mounts.phase == .riding)
        #expect(mounts.drive?.isSteerable == true)
        #expect(mounts.ridesStolenMount)
        #expect(mounts.savedRide() == ride)
        #expect(mounts.resume(ride, on: .horse, saddleBone: "SaddleBone", isStolen: true) == nil)
    }

    @Test func theRideWaitsForThePlayersGraph() {
        let mounts = MountCoordinator(world: world)
        world.takesRide = false
        let ride = SavedRide(carrier: Self.mount)
        #expect(mounts.resume(ride, on: .horse, saddleBone: "SaddleBone", isStolen: false) == nil)
        #expect(!mounts.isActive)
    }

    /// No save is made while the player gets on.
    @Test func aRideThatOnlyStartsIsNotSaved() {
        let mounts = MountCoordinator(world: world)
        mounts.mount(Self.mount)
        #expect(mounts.savedRide() == nil)
    }

    @Test(arguments: [true, false])
    func aDragonGoesOnWithItsOrders(flies: Bool) {
        let mounts = MountCoordinator(world: world)
        let dragon = SavedRide.Dragon(
            flies: flies, waitingOrder: flies ? .returnToPoint : nil, isFlightMarked: flies,
            landTimer: 2, orbitMarker: SIMD3(9000, 0, 0)
        )
        let ride = SavedRide(carrier: Self.mount, dragon: dragon)
        let commands = mounts.resume(
            ride, on: .dragon, saddleBone: "NPC Saddlebone", isStolen: false
        )
        #expect(commands?.first == .raiseOnPlayer("DragonMountEnterInstant"))
        #expect(mounts.drive?.flight?.phase == (flies ? .cruising : .grounded))
        #expect(mounts.savedRide() == ride)
    }

    @Test func aDragonAskedToLandStillLands() {
        let mounts = MountCoordinator(world: world)
        let ride = SavedRide(carrier: Self.mount, dragon: SavedRide.Dragon(
            flies: true, waitingOrder: .land, orbitMarker: .zero
        ))
        _ = mounts.resume(ride, on: .dragon, saddleBone: "NPC Saddlebone", isStolen: false)
        #expect(mounts.dragonOrders.landingRequested)
        #expect(mounts.savedRide() == ride)
    }
}
