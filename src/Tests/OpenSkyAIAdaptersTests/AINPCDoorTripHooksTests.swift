// What a door trip asks of the session: the action, the use, the fade length, and the room a
// leader leaves for its followers.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AINPCDoorTripHooksTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x20)
    private static let friend = ReferenceKey.plugin(name: "test.esm", objectID: 0x21)
    private static let door = FormID(0x210)

    private let host = AIHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let idles = FakeIdlePort()

    init() {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        host.fakeStreamer.events.onCellAttachedValue = FrameSchedule()
        host.fakeScripts.bridge = bridge
        host.fakeIdleWorld.idles = idles
    }

    private func hooks() throws -> NPCDoorTripHooks {
        let hooks = AINPCMovementStepsTests.Hooks()
        AINPCMovementSteps(hosts: host).register(on: hooks)
        return try #require(hooks.npcDoorTrips)
    }

    /// Loads the door, with its `DOOR` base.
    @discardableResult
    private func loadDoor(flags: UInt8 = 0) throws -> RuntimeReferenceEntry {
        let record = try CellSceneFixture().refrRecord(
            formID: Self.door.rawValue, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: SIMD3(1, 2, 3), rotation: .zero)
        )
        let base = ESMFixture.record(
            "DOOR", formID: 0x100, data: ESMFixture.field("FNAM", Data([flags]))
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("DOOR", contents: base)
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
        let entry = try RuntimeReferenceEntry(
            key: .plugin(name: "test.esm", objectID: 0x210), formID: Self.door,
            isPersistent: false,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(record)))
        )
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        return entry
    }

    private static func report(failure: String?) -> IdleReport {
        IdleReport(
            actor: actor, source: "action", trace: [], chosen: nil, plan: nil, seconds: 2.5,
            failure: failure
        )
    }

    @Test func anAutomaticDoorIsKnownByItsBase() throws {
        let hooks = try hooks()
        #expect(!hooks.isAutomatic(Self.door))
        try loadDoor()
        #expect(!hooks.isAutomatic(Self.door))
        try loadDoor(flags: 2)
        #expect(hooks.isAutomatic(Self.door))
    }

    @Test func theActionGivesItsSecondsOnlyWhenItPlays() throws {
        let hooks = try hooks()
        #expect(hooks.act(Self.actor, Self.door) == nil, "a door that is not loaded")
        let entry = try loadDoor()
        #expect(hooks.act(Self.actor, Self.door) == nil, "a creature has no idle for it")
        idles.fireActionResult = Self.report(failure: "no clip")
        #expect(hooks.act(Self.actor, Self.door) == nil)
        idles.fireActionResult = Self.report(failure: nil)
        #expect(hooks.act(Self.actor, Self.door) == 2.5)
        #expect(idles.fireActionCalls.last?.action == "ActionActivate")
        #expect(idles.fireActionCalls.last?.target == entry.key)
    }

    @Test func aClosedDoorSwingsAndAnOpenOneCloses() throws {
        let hooks = try hooks()
        bridge.activateResult = PapyrusActivationOutcome.none
        hooks.use(Self.actor, Self.door)
        #expect(bridge.activateCalls.isEmpty, "a door that is not loaded")
        let entry = try loadDoor()
        hooks.use(Self.actor, Self.door)
        #expect(host.fakeStreamer.actors.swingLoadDoorCalls == [Self.door])
        #expect(host.fakeWorldState.setCalls.isEmpty)

        var open = ReferenceState(baseline: entry)
        open.activation.isOpen = true
        host.fakeWorldState.resolvedStateResult = open
        hooks.use(Self.actor, Self.door)
        #expect(host.fakeStreamer.actors.swingLoadDoorCalls.count == 1)
        let closed = host.fakeWorldState.setCalls.compactMap {
            $0.component as? ReferenceActivationState
        }
        #expect(closed.map(\.isOpen) == [false])
        #expect(bridge.activateCalls.map(\.target) == [entry.key, entry.key])
        #expect(bridge.activateCalls.map(\.togglesOpen) == [false, false])
    }

    @Test func aSummonedCreatureFadesSlower() throws {
        let hooks = try hooks()
        bridge.fadeBodyOutResult = true
        for kind in [nil, CommandedActor.Kind.reanimated, .summoned] {
            host.fakeMagic.commanded = kind.map {
                [CommandedActor(
                    actor: Self.actor, caster: .player, kind: $0, holder: .player, sequence: 1
                )]
            } ?? []
            #expect(hooks.fadeOut(Self.actor) {})
        }
        #expect(bridge.fadeBodyOutCalls.map(\.seconds) == [0.5, 0.5, 3])
        hooks.fadeBackIn(Self.actor)
        #expect(bridge.fadeBodyBackInCalls == [Self.actor])
        host.fakeScripts.bridge = nil
        #expect(!hooks.fadeOut(Self.actor) {})
    }

    /// Followers and commanded actors count once each, and a circle of followers ends.
    @Test func aLeaderLandsAheadOfItsFollowers() throws {
        let hooks = try hooks()
        try loadDoor()
        #expect(hooks.leaderRoom(Self.actor, Self.door) == nil)
        host.fakePackages.followersResult = [Self.actor, Self.friend]
        let loop = FakeCombatLoopRuntimePort()
        loop.commanders = [Self.friend: Self.actor]
        host.fakeCombat.loop = loop
        // One follower and the leader take two body radii, and there are 10 units on top.
        let bodies = try #require(hooks.leaderRoom(Self.actor, Self.door)).distance - 10
        #expect(bodies > 0)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero, scale: 2
        )
        #expect(hooks.leaderRoom(Self.actor, Self.door)?.distance == 2 * bodies + 10)
        host.fakeStreamer.referenceEntryFormIDResult = nil
        #expect(hooks.leaderRoom(Self.actor, Self.door) == nil)
    }
}
