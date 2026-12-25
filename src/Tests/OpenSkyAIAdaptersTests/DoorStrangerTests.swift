// An owner that locks up looks for a stranger first: it warns the stranger, unlocks the
// doors, and locks them once the stranger is gone
// (docs/skyrim/crime/bounty.md#owners-lock-and-unlock).

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct DoorStrangerTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let sight = FakePerceptionRuntimePort()
    private let scene = FakeCellScenePort()
    private static let cell = CellSceneLocation.interior(FormID(0x900))
    private static let cellKey = PackageRuntimeFixture.key(0x900)
    private static let owner = PackageRuntimeFixture.key(0x711)

    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        bridge.gameNativesValue = PapyrusGameNatives()
        bridge.referenceKeyResult = Self.cellKey
        bridge.scriptedStateResult = ScriptedReferenceState()
        bridge.lockStateResult = ReferenceLockState(isLocked: false, level: 0, key: nil)
        host.fakeScripts.bridge = bridge
        let keeper = try PackageRuntimeFixture.residentActor(0x711, base: 0x710)
        host.fakeStreamer.residents.residentReferenceIndexResult = RuntimeReferenceIndex(
            entries: [keeper]
        )
        host.fakeStreamer.referenceEntryKeyResult = keeper
        host.fakeStreamer.cellLocationResult = Self.cell
        host.fakeStreamer.currentCellLocation = Self.cell
        scene.trespass = CellTrespassFlags()
        host.fakeStreamer.residents.residentSceneResult = scene
        sight.stateResult = DetectionPairState(value: 1)
        host.fakePerception.runtime = sight
    }

    private func lockUp(warns: Bool = true) -> PackageActionResult {
        adapter.worlds.packageAction(
            .setDoorsLocked(true, warns: warns, center: .zero, radius: 0), actor: Self.owner
        )
    }

    @Test func aPackageWithoutTheWarningLocksAtOnce() {
        #expect(lockUp(warns: false) == .done)
        #expect(host.fakeStoryWorld.sayTopicCalls.isEmpty)
    }

    private func locksAtOnce() -> Bool {
        lockUp() == .done && host.fakeStoryWorld.sayTopicCalls.isEmpty
    }

    @Test func aSeenStrangerIsWarnedOnceAndTheOwnerWaitsUntilItLeft() {
        let wait = PackageActionResult.retry(afterSeconds: OwnerDoorLocksAdapter.leaveCheckSeconds)
        #expect(lockUp() == wait)
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.speaker) == [Self.owner])
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.lookAt) == [.player])
        #expect(bridge.updateScriptedStateCalls == [Self.cellKey])

        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.warnedToLeave: true]
        )
        #expect(lockUp() == wait, "the stranger is still there")
        host.fakeStreamer.currentCellLocation = nil
        #expect(lockUp() == .done)
        #expect(host.fakeStoryWorld.sayTopicCalls.count == 1, "warned once")
        #expect(Set(bridge.updateScriptedStateCalls) == [Self.cellKey])
    }

    /// The mark is saved and the owner's wait is not, so the owner clears an old mark.
    @Test func anOldMarkIsClearedBeforeTheScan() {
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.warnedToLeave: true]
        )
        _ = lockUp()
        #expect(bridge.updateScriptedStateCalls.first == Self.cellKey)
    }

    @Test func oneOwnerForgetsWithoutTheOther() {
        let warned = WarnedStrangers()
        let other = PackageRuntimeFixture.key(0x712)
        warned.note(.player, owner: Self.owner, cell: Self.cellKey)
        warned.note(.player, owner: other, cell: Self.cellKey)
        #expect(warned.stranger(of: other, in: Self.owner) == nil, "another cell")
        warned.forget(Self.owner)
        #expect(warned.stranger(of: Self.owner, in: Self.cellKey) == nil)
        #expect(warned.hasOwner(in: Self.cellKey))
        warned.forget(other)
        #expect(!warned.hasOwner(in: Self.cellKey))
    }

    @Test func aStrangerLostAMomentAgoStillCounts() {
        var pair = DetectionPairState()
        pair.secondsSinceDetected = 4.9
        sight.stateResult = pair
        #expect(!locksAtOnce())
    }

    @Test func aStrangerLostLongerAgoIsForgotten() {
        var pair = DetectionPairState()
        pair.secondsSinceDetected = 5
        sight.stateResult = pair
        #expect(locksAtOnce())
    }

    @Test func aFriendOfTheCellsOwnerIsNoStranger() {
        host.fakeCrime.isOwnerOrFriendResult = true
        #expect(locksAtOnce())
        #expect(host.fakeCrime.isOwnerOrFriendCalls.map(\.key) == [.player])
    }

    @Test func aFriendOfTheNPCIsNoStranger() {
        host.fakeFactions.reactionResult = .friend
        #expect(locksAtOnce())
    }

    @Test func aPublicCellNeedsNoWarning() {
        scene.trespass = CellTrespassFlags(isPublicArea: true)
        #expect(locksAtOnce())
    }

    @Test func someoneKnockedDownIsNoStranger() {
        host.fakeRagdoll.knockdowns.isKnockedDownResult = true
        #expect(locksAtOnce())
    }

    @Test func aPlayerElsewhereIsNoStranger() {
        host.fakeStreamer.currentCellLocation = nil
        #expect(locksAtOnce())
    }

    /// Puts an NPC beside the owner in a room the player is not in.
    private func addNPC(secondsSinceDetected: Float?) throws -> ReferenceKey {
        host.fakeStreamer.currentCellLocation = nil
        sight.secondsSinceDetectedResult = secondsSinceDetected
        host.fakeStreamer.residents.residentReferenceIndexResult = try RuntimeReferenceIndex(
            entries: [
                PackageRuntimeFixture.residentActor(0x711, base: 0x710),
                PackageRuntimeFixture.residentActor(0x722, base: 0x720)
            ]
        )
        return PackageRuntimeFixture.key(0x722)
    }

    @Test func anNPCThatMayNotStayIsWarnedToo() throws {
        let npc = try addNPC(secondsSinceDetected: 0)
        #expect(!locksAtOnce())
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.lookAt) == [npc])
        #expect(sight.secondsSinceDetectedCalls.map(\.target) == [npc])
        #expect(sight.secondsSinceDetectedCalls.map(\.observer) == [Self.owner])
    }

    /// The owner waits for the check of the NPC without a word, then locks the doors.
    @Test func theOwnerWaitsForTheCheckOfAnNPC() throws {
        _ = try addNPC(secondsSinceDetected: nil)
        #expect(lockUp() == .retry(afterSeconds: OwnerDoorLocksAdapter.leaveCheckSeconds))
        #expect(host.fakeStoryWorld.sayTopicCalls.isEmpty)
        #expect(bridge.updateScriptedStateCalls.isEmpty)
        sight.secondsSinceDetectedResult = .infinity
        #expect(locksAtOnce())
    }

    /// A friend costs no detection check.
    @Test func anNPCThatMayStayIsNotAskedAbout() throws {
        _ = try addNPC(secondsSinceDetected: nil)
        host.fakeCrime.isOwnerOrFriendResult = true
        #expect(locksAtOnce())
        #expect(sight.secondsSinceDetectedCalls.isEmpty)
    }

    @Test func aDeadOwnerLocksNothing() {
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(lockUp() == .failed)
    }

    /// A faction's load door asks for the rank on the door; without one, any member may.
    @Test func aFactionDoorAsksItsRank() throws {
        host.fakePerception.runtime = nil
        #expect(try locks(asked: nil, held: 0))
        #expect(try !locks(asked: nil, held: -1), "a listing at -1 is no member")
        #expect(try !locks(asked: nil, held: -2))
        #expect(try !locks(asked: 2, held: 1))
        #expect(try locks(asked: 2, held: 2))
        #expect(try !locks(asked: nil, held: nil), "no member")
    }

    private func locks(asked: UInt32?, held: Int8?) throws -> Bool {
        bridge.writeCalls = []
        bridge.factionRankResult = .some(held)
        host.fakeStreamer.residents.residentReferenceIndexResult = try RuntimeReferenceIndex(
            entries: [Self.door(owner: 0x999, rank: asked)]
        )
        return lockUp() == .done && bridge.writeCalls.count == 1
    }

    private static func door(owner: UInt32, rank: UInt32?) throws -> RuntimeReferenceEntry {
        var fields = PackageRuntimeFixture.formIDField("NAME", 0x700)
            + ESMFixture.field("DATA", Data(count: 24))
            + ESMFixture.field(
                "XTEL", PackageRuntimeFixture.formIDData(0x951) + Data(count: 28)
            )
            + PackageRuntimeFixture.formIDField("XOWN", owner)
        if let rank {
            fields += PackageRuntimeFixture.formIDField("XRNK", rank)
        }
        let reference = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x950, data: fields)
        ))
        return RuntimeReferenceEntry(
            key: PackageRuntimeFixture.key(0x950), formID: FormID(0x950), isPersistent: false,
            record: .reference(reference)
        )
    }
}
