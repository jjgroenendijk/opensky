// A cell's lock list while its listed actors leave: they walk to an intruder who stays,
// and go back to their packages when the list ends (docs/skyrim/world/locks.md#cell-lock-lists).

import Foundation
@testable import OpenSkyAIAdapters
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct CellLockListPursuitTests {
    private static let shop = FormID(0x1234)
    private static let door = FormID(0x210)
    private let host = AIHost()
    private let keeper: ReferenceKey

    init() throws {
        let entry = try PackageRuntimeFixture.residentActor(0x900, base: 0x500)
        keeper = entry.key
        host.fakeStreamer.placedRecords = try Self.records(owner: 0x500)
        let scene = FakeCellScenePort()
        scene.location = .interior(Self.shop)
        scene.referencesValue = RuntimeReferenceIndex(entries: [entry])
        host.fakeStreamer.interiorScene = scene
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        let session = FakeGameSessionPort()
        session.locomotion.status.feetPosition = SIMD3(10, 0, 0)
        host.gameSession = session
        host.fakeStreamer.actors.moveActorResult = .started
    }

    /// The shop, its load door, and its lock list, owned by `owner` or by nobody.
    private static func records(owner: UInt32?) throws -> PlacedRecordLookup {
        let fixtures = try CellSceneFixture()
        let cells = fixtures.interiorCellGroup(
            formID: Self.shop.rawValue,
            refs: fixtures.refrRecord(
                formID: Self.door.rawValue, base: 0x700,
                teleport: TeleportFixture(door: 0x999, position: .zero, rotation: .zero)
            ),
            cellFields: ESMFixture.field("XILL", PackageRuntimeFixture.formIDData(0x500))
                + (owner.map {
                    ESMFixture.field("XOWN", PackageRuntimeFixture.formIDData($0))
                } ?? Data())
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "NPC_", contents: ESMFixture.record("NPC_", formID: 0x500, data: Data())
                )
                + ESMFixture.topGroup("CELL", contents: cells)
        )
        return PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
    }

    private func leaving(_ isLeaving: Bool) {
        var readout = NPCMovementReadout(
            actor: keeper, state: .moving, feetPosition: .zero, yaw: 0,
            waypointIndex: 0, waypointCount: 1, gait: LocomotionStatus().gait, repathCount: 0
        )
        readout.doorsAhead = isLeaving ? [Self.door] : []
        host.fakeStreamer.actors.npcMovementReadoutsResult = [readout]
    }

    private var pursuit: CellLockListPursuit {
        CellLockListPursuit(hosts: host)
    }

    @Test func aKeeperWhoLeavesWalksToThePlayerOnceASecond() {
        var state = CellLockListPursuitState()
        leaving(true)
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == Self.shop)
        #expect(host.fakePackages.suspendCalls == [keeper])
        #expect(host.fakeStreamer.actors.moveActorCalls.first?.point == SIMD3(10, 0, 0))
        pursuit.step(&state, seconds: 0.5)
        #expect(host.fakeStreamer.actors.moveActorCalls.count == 1)
        pursuit.step(&state, seconds: 0.6)
        #expect(host.fakeStreamer.actors.moveActorCalls.count == 2)
        #expect(host.fakePackages.suspendCalls == [keeper], "suspended once")
    }

    @Test func aKeeperWhoStaysPursuesNobody() {
        var state = CellLockListPursuitState()
        leaving(false)
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == nil)
        #expect(host.fakeStreamer.actors.moveActorCalls.isEmpty)
    }

    @Test func anOwnersLockEndsTheListUntilTheKeeperSetsOffAgain() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.gameNativesValue = PapyrusGameNatives()
        bridge.referenceKeyResult = .generated(7)
        host.fakeScripts.bridge = bridge
        var state = CellLockListPursuitState()
        leaving(true)
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == Self.shop)

        bridge.gameNativesValue?.ownerLocks = [PapyrusOwnerLock(
            reference: .plugin(name: "test.esm", objectID: Self.door.rawValue), isLocked: false
        )]
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == nil)
        #expect(host.fakePackages.resumeCalls == [keeper])
        #expect(bridge.gameNativesValue?.ownerLocks.isEmpty == true)
        #expect(bridge.updateScriptedStateCalls == [.generated(7)])
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == nil, "the same way out does not turn it on again")

        leaving(false)
        pursuit.step(&state, seconds: 0.1)
        leaving(true)
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == Self.shop)
    }

    @Test func anOwnersLockInACellWithNoOwnerChangesNothing() throws {
        host.fakeStreamer.placedRecords = try Self.records(owner: nil)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.gameNativesValue = PapyrusGameNatives()
        bridge.referenceKeyResult = .generated(7)
        host.fakeScripts.bridge = bridge
        var state = CellLockListPursuitState()
        leaving(true)
        pursuit.step(&state, seconds: 0.1)
        bridge.gameNativesValue?.ownerLocks = [PapyrusOwnerLock(
            reference: .plugin(name: "test.esm", objectID: Self.door.rawValue), isLocked: false
        )]
        pursuit.step(&state, seconds: 0.1)
        #expect(state.activeCell == Self.shop)
        #expect(bridge.updateScriptedStateCalls.isEmpty)
        #expect(host.fakeCrime.isLockListActive, "the player may not wait or sleep")
    }

    @Test func theOwnerIsLeftAloneAndThePursuerResumes() {
        var state = CellLockListPursuitState()
        leaving(true)
        pursuit.step(&state, seconds: 0.1)
        host.fakeCrime.playerOwnsInteriorResult = true
        pursuit.step(&state, seconds: 1)
        #expect(host.fakePackages.resumeCalls == [keeper])
        #expect(state.pursuers.isEmpty)
    }

    @Test func leavingTheInteriorEndsThePursuit() {
        var state = CellLockListPursuitState()
        leaving(true)
        pursuit.step(&state, seconds: 0.1)
        host.fakeStreamer.interiorScene = nil
        pursuit.step(&state, seconds: 0.1)
        #expect(host.fakePackages.resumeCalls == [keeper])
        #expect(state.activeCell == nil)
    }

    @Test func aKeeperInCombatIsNotTakenOver() {
        var state = CellLockListPursuitState()
        leaving(true)
        host.fakeActorWorld.isInCombatResult = true
        pursuit.step(&state, seconds: 0.1)
        #expect(host.fakePackages.suspendCalls.isEmpty)
        #expect(host.fakeStreamer.actors.moveActorCalls.isEmpty)
    }
}
