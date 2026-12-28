// An NPC puts its weapon away, plays the mount clip with its mount, and is in the saddle on the
// clip's end mark, or at once when no clip can play.

import Foundation
@testable import OpenSkyActorAdapters
import OpenSkyBehavior
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyPlayer
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RiderBoardingsTests {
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
        host.fakeVehicles.seatResult = true
        vehicles = VehicleWorldAdapter(game: host, stage: nil)
    }

    private func step(_ seconds: Float = 0.1) {
        vehicles.boardings.advance(by: seconds)
    }

    private func getOn() {
        vehicles.getOn(
            Self.rider, mount: Self.horse, bone: "SaddleBone", from: SIMD3(30, 200, 5)
        )
    }

    /// A loaded horse of a race with a mount offset.
    private func placeTheHorse() throws {
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: SIMD3(100, 200, 5), rotation: .zero
        )
        var data = Data(count: 128)
        data.append(NIFBlockFixture.floats([-50, 0, 0, 0, 0, 0, 0, 0, 0]))
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x131FD, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
    }

    /// The names of the graph's flags all answer the same.
    private func weaponMoves(_ moves: Bool) {
        graphs.variableResult = .bool(moves)
    }

    /// The clip links the rider to its mount. Its own graph plays the clip until it sits.
    @Test func aRiderKeepsItsGraphWhileItGetsOn() {
        let core = FakeVehicleCorePort()
        let port = FakeVehiclePort()
        port.core = core
        host.fakeVehicleWorld.vehicles = port
        let reads = ActorGraphWorldAdapter.GraphReads(
            owner: ActorGraphWorldAdapter(game: host, stage: nil)
        )
        #expect(!reads.playsRiderClips(Self.rider))
        core.links = [Self.rider: VehicleLink(carrier: Self.horse, seat: .bone("SaddleBone"))]
        #expect(reads.playsRiderClips(Self.rider))
        host.fakeVehicleWorld.isGettingOnResult = true
        #expect(!reads.playsRiderClips(Self.rider))
    }

    @Test func theWeaponGoesAwayBeforeTheClip() throws {
        try placeTheHorse()
        graphs.isStartingResult = true
        getOn()
        let calls = host.fakeStreamer.actors.placeStandingActorCalls
        #expect(calls.map(\.transform.position) == [SIMD3(30, 200, 5)], "it stands on its place")
        step()
        #expect(graphs.raiseCalls.isEmpty, "its graph still loads")

        graphs.isStartingResult = false
        graphs.wouldTakeResult = true
        weaponMoves(true)
        step()
        #expect(graphs.raiseCalls.isEmpty, "a clip with the weapon plays")
        weaponMoves(false)
        graphs.raiseResult = true
        step()
        step()
        #expect(graphs.raiseCalls.count == 1, "the graph has not read it yet")
        graphs.handledResult = false
        step()
        #expect(graphs.raiseCalls.map(\.event) == ["Unequip", "Unequip"], "it is asked again")
        weaponMoves(true)
        step(100)
        #expect(vehicles.isGettingOn(Self.rider), "without a time limit")
        #expect(host.fakeIdles.startPairCalls.isEmpty)
        #expect(!vehicles.dismount(Self.rider, atOnce: false))
        #expect(vehicles.isGettingOn(Self.rider))
    }

    /// The weapon is away at the second step.
    private func playTheClip() throws {
        try placeTheHorse()
        graphs.wouldTakeResult = true
        graphs.raiseResult = true
        graphs.handledResult = true
        host.fakeIdles.startPairResult = true
        getOn()
        step()
        step()
    }

    @Test func theRiderSitsAtTheMarkOfItsClip() throws {
        try playTheClip()
        #expect(host.fakeIdles.startPairCalls.map(\.event) == ["HorseEnter"])
        #expect(host.fakeIdles.startPairCalls.map(\.partner) == [Self.horse])
        #expect(host.fakeVehicles.followClipCalls.map(\.mount) == [Self.horse])
        let calls = host.fakeStreamer.actors.placeStandingActorCalls
        let place = try #require(calls.last?.transform)
        #expect(simd_distance(place.position, SIMD3(50, 200, 5)) < 0.1, "beside the horse")
        #expect(abs(place.rotation.z - .pi / 2) < 0.001, "it looks at the horse")

        host.fakeVehicles.core.mounts = [Self.rider: Self.horse]
        step()
        vehicles.handleBodyEvent("pairedStop", from: Self.horse)
        #expect(vehicles.isGettingOn(Self.rider))
        vehicles.handleBodyEvent("pairedStop", from: Self.rider)
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.map(\.horse) == [Self.horse])
        #expect(host.fakeNpcAnimation.rideCalls.map(\.rider) == [Self.rider])
    }

    @Test func aClipWithoutItsMarkEndsInTheSaddle() throws {
        try playTheClip()
        host.fakeVehicles.core.mounts = [Self.rider: Self.horse]
        step(15)
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.count == 1)
    }

    @Test func aRiderTakenOffDuringTheClipDoesNotSit() throws {
        try playTheClip()
        step()
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.isEmpty)
    }

    @Test func aGraphThatNeverStartsPutsTheRiderInTheSaddle() throws {
        try placeTheHorse()
        graphs.isStartingResult = true
        getOn()
        step(7.9)
        #expect(vehicles.isGettingOn(Self.rider))
        step(0.2)
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.map(\.horse) == [Self.horse])
    }

    /// The caller then runs the whole start again.
    @Test(arguments: [true, false])
    func aClipThatCannotStartEndsIt(takesTheEvent: Bool) throws {
        try placeTheHorse()
        graphs.wouldTakeResult = takesTheEvent
        graphs.raiseResult = true
        graphs.handledResult = true
        getOn()
        step(8)
        step()
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.isEmpty)
    }

    @Test func aRiderWithoutAGraphOrAMountThatIsNotLoadedSitsAtOnce() {
        getOn()
        step()
        #expect(host.fakeVehicles.seatCalls.count == 1)
        host.fakeActorGraphWorld.canRunGraphResult = false
        getOn()
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.count == 2)
    }

    @Test func aHorseWithARiderIsLeft() throws {
        try placeTheHorse()
        host.fakeVehicles.core
            .mounts = [ReferenceKey.plugin(name: "base.esm", objectID: 0x22): Self.horse]
        getOn()
        step()
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.isEmpty)
    }

    @Test func aDeathOrAnOrderAtOnceEndsIt() throws {
        try placeTheHorse()
        getOn()
        #expect(!vehicles.dismount(Self.rider, atOnce: true), "it has no saddle to leave yet")
        #expect(!vehicles.isGettingOn(Self.rider))
        getOn()
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.rider, feet: .zero, isDead: true
        )
        step()
        #expect(!vehicles.isGettingOn(Self.rider))
        getOn()
        vehicles.leaveAllVehicles()
        #expect(!vehicles.isGettingOn(Self.rider))
        #expect(host.fakeVehicles.seatCalls.isEmpty)
    }

    /// The offset of `HorseRace` answers for a horse whose race is not known.
    @Test func aHorseThatIsNotLoadedHasAPlaceToo() throws {
        #expect(vehicles.boardingPlace(on: Self.horse) == nil, "nobody knows where it is")
        try placeTheHorse()
        host.fakeEffectsWorld.raceResult = nil
        let place = try #require(vehicles.boardingPlace(on: Self.horse))
        #expect(simd_distance(place.position, SIMD3(36.521, 200, 5)) < 0.01)
    }
}
