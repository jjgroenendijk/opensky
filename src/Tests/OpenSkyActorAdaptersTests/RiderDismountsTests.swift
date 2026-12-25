// An NPC rider starts its graph, plays the dismount clip with its mount, and is taken off by
// the clip's exit event, by a death, or by the time limit.

@testable import OpenSkyActorAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct RiderDismountsTests {
    private let host = ActorHost()
    private let vehicles: VehicleWorldAdapter
    private static let rider = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let horse = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    private var graphs: FakeActorGraphPort {
        host.fakeActorGraphs
    }

    init() {
        host.fakeActorGraphWorld.graphs = host.fakeActorGraphs
        host.fakeActorGraphWorld.canRunGraphResult = true
        host.fakeIdleWorld.idles = host.fakeIdles
        host.fakeIdles.endKillMoveHoldResult = .notHeld
        host.fakeIdles.startPairResult = true
        host.fakeVehicles.core.mounts = [Self.rider: Self.horse]
        vehicles = VehicleWorldAdapter(game: host, stage: nil)
    }

    private func step(_ seconds: Float = 0.1) {
        vehicles.run(vehicles.dismounts.advance(by: seconds))
    }

    @Test func theClipTakesTheRiderOff() {
        graphs.isStartingResult = true
        #expect(vehicles.dismount(Self.rider, atOnce: false))
        #expect(!vehicles.dismount(Self.rider, atOnce: false), "it is getting off already")
        #expect(vehicles.isGettingOff(Self.rider))
        #expect(host.fakeStreamer.actors.stopActorCalls == [Self.horse])
        step()
        #expect(graphs.raiseCalls.isEmpty, "its graph still loads")

        graphs.isStartingResult = false
        graphs.raiseResult = true
        step()
        step()
        #expect(graphs.raiseCalls.map(\.event) == ["HorseEnterInstant"], "it is raised once")

        graphs.wouldTakeResult = true
        step()
        #expect(host.fakeIdles.startPairCalls.map(\.event) == ["HorseExit"])
        #expect(host.fakeIdles.startPairCalls.map(\.lead) == [Self.rider])
        #expect(host.fakeIdles.startPairCalls.map(\.partner) == [Self.horse])
        #expect(host.fakeVehicles.followClipCalls.map(\.mount) == [Self.horse])

        step(2)
        vehicles.handleBodyEvent("FootLeft", from: Self.rider)
        vehicles.handleBodyEvent("HorseExitOut", from: Self.horse)
        #expect(host.fakeVehicles.getOffCalls.isEmpty)
        vehicles.handleBodyEvent("HorseExitOut", from: Self.rider)
        #expect(host.fakeVehicles.getOffCalls == [Self.rider])
        #expect(!vehicles.isGettingOff(Self.rider))
    }

    @Test func aSwimmingMountTakesTheSwimmingClip() {
        host.fakeStreamer.actors.npcMovement.isSwimmingResult = true
        graphs.wouldTakeResult = true
        vehicles.dismount(Self.rider, atOnce: false)
        step()
        #expect(host.fakeIdles.startPairCalls.map(\.event) == ["HorseExitSwim"])
    }

    @Test func aRiderWithoutAClipIsOffAtOnce() {
        host.fakeActorGraphWorld.canRunGraphResult = false
        #expect(vehicles.dismount(Self.rider, atOnce: false))
        #expect(host.fakeVehicles.getOffCalls == [Self.rider])
        #expect(host.fakeNpcAnimation.dismountCalls == [Self.rider])

        host.fakeActorGraphWorld.canRunGraphResult = true
        #expect(vehicles.dismount(Self.rider, atOnce: true))
        #expect(host.fakeVehicles.getOffCalls.count == 2)

        graphs.wouldTakeResult = true
        host.fakeIdles.startPairResult = false
        vehicles.dismount(Self.rider, atOnce: false)
        step()
        #expect(host.fakeVehicles.getOffCalls.count == 3, "the graph refused the clip")

        host.fakeVehicles.core.mounts = [:]
        #expect(!vehicles.dismount(Self.rider, atOnce: false), "it rides nothing")
    }

    @Test func theTimeLimitOrADeathEndsTheClip() {
        graphs.wouldTakeResult = true
        vehicles.dismount(Self.rider, atOnce: false)
        step(7.9)
        #expect(vehicles.isGettingOff(Self.rider))
        step(0)
        step(0.2)
        #expect(!vehicles.isGettingOff(Self.rider), "the mark ends before the clip's limit")
        #expect(host.fakeVehicles.getOffCalls.isEmpty)
        step(7)
        #expect(host.fakeVehicles.getOffCalls == [Self.rider])

        vehicles.dismount(Self.rider, atOnce: false)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.rider, feet: .zero, isDead: true
        )
        step()
        #expect(host.fakeVehicles.getOffCalls.first == Self.rider)
        #expect(host.fakeVehicles.getOffCalls.count >= 2)
        #expect(host.fakeRagdoll.collapseCalls.isEmpty, "a dead rider does not fall alive")
    }

    /// A rider whose mount died falls from the saddle, except a race that nothing knocks down.
    @Test func aDroppedRiderFallsWithNoPush() {
        host.fakeRagdoll.collapseResult = true
        vehicles.run([.riderDrops(Self.rider)])
        #expect(host.fakeRagdoll.collapseCalls.map(\.key) == [Self.rider])
        #expect(host.fakeRagdoll.collapseCalls.map(\.downTime) == [15])
    }

    @Test func aBoneIsPlacedByTheActorThatOwnsIt() {
        #expect(vehicles.place(ofBone: "SaddleBone", on: .player) == nil, "no session yet")
        let session = FakeGameSessionPort()
        session.walkController.feetPosition = SIMD3(10, 20, 100)
        session.freeFlyCamera = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.gameSession = session
        host.fakeIdles.idleBoneResult = SIMD3(0, 0, 60)
        #expect(vehicles.place(ofBone: "SaddleBone", on: .player) == SIMD3(10, 20, 160))
    }

    @Test func withoutAPairedClipTheRiderHasNoClipPlace() {
        host.gameSession = FakeGameSessionPort()
        #expect(vehicles.vehicleClipPlace(of: Self.rider, on: Self.horse) == nil)
        #expect(vehicles.vehicleClipPlace(of: .player, on: Self.horse) == nil)
    }

    @Test func aRideThatEndedElsewhereIsForgotten() {
        vehicles.dismount(Self.rider, atOnce: false)
        host.fakeVehicles.core.mounts = [:]
        step()
        #expect(!vehicles.isGettingOff(Self.rider))
        host.fakeVehicles.core.mounts = [Self.rider: Self.horse]
        vehicles.dismount(Self.rider, atOnce: false)
        vehicles.leaveAllVehicles()
        #expect(!vehicles.isGettingOff(Self.rider))
        #expect(host.fakeVehicles.getOffCalls.isEmpty)
    }
}
