// The player's look: the target's ball must touch the camera's view, then one of three rays
// must be free. An NPC's look: its last detection check of an actor.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyRenderCore
@testable import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct ScriptSightCheckTests {
    private static let target = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x41)
    private static let targetID = FormID(0x41)
    private static let guardKey = ReferenceKey.generated(3)
    private static let wall = InteractionRayHit(
        reference: FormID(0x99), position: SIMD3(50, 0, 0), distance: 50
    )

    private let host = ScriptHost()
    private let state = ScriptPartState()
    /// The bridge does not keep its references alive.
    private let references = FakeWorldReferences(entries: [])

    init() throws {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.gameSession = session
        let renderer = try #require(FakeRendererPort())
        host.renderer = renderer
        let records = FakeWorldRecords()
        let plugins = try [("Skyrim.esm", ESMFixture.plugin(records: [
            ESMFixture.record("STAT", formID: 0x40, data: ESMFixture.field(
                "OBND", ESMFixture.u16(0, 0, 0, 20, 20, 100)
            ))
        ]))]
        records.locationKeywords = KeywordStore(index: RecordIndex(
            plugins: plugins, recordTypes: RecordIndex.referenceRecordTypes
        ))
        records.presentationRecords = PresentationRecordStore(plugins: plugins)
        host.worldRecords = records
    }

    private func check(at position: SIMD3<Float>) throws -> ScriptSightCheck {
        var placement = Data()
        for value in [position.x, position.y, position.z, 0, 0, 0] {
            placement.appendFloat32(value)
        }
        let placed = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR", formID: 0x41, data: ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
                + ESMFixture.field("DATA", placement)
        )))
        let entry = RuntimeReferenceEntry(
            key: Self.target, formID: Self.targetID, isPersistent: true, record: .reference(placed)
        )
        host.fakeStreamer.referenceEntryKeyResult = entry
        references.index = RuntimeReferenceIndex(entries: [entry])
        return ScriptSightCheck(game: host, state: state, bridge: PapyrusWorldStateBridge(
            worldState: WorldStateStore(), references: references
        ))
    }

    @Test func threeRaysGoToTheHeightsOfAHiddenTarget() throws {
        host.fakeStreamer.collision.sightHitResult = Self.wall
        let check = try check(at: SIMD3(200, 0, 0))
        #expect(check.look(from: .player, at: Self.target) == .checked(false))
        let calls = host.fakeStreamer.collision.sightHitCalls
        #expect(calls.map { ($0.direction * $0.maximumDistance).z.rounded() }
            == [75, 50, 25])
    }

    @Test func oneFreeRayOrAHitOnTheTargetIsEnough() throws {
        let check = try check(at: SIMD3(200, 0, 0))
        #expect(check.look(from: .player, at: Self.target) == .checked(true))
        #expect(host.fakeStreamer.collision.sightHitCalls.count == 1)
        host.fakeStreamer.collision.sightHitResult = InteractionRayHit(
            reference: Self.targetID, position: SIMD3(190, 0, 0), distance: 190
        )
        #expect(check.look(from: .player, at: Self.target) == .checked(true))
    }

    @Test func aTargetOutsideTheViewCostsNoRay() throws {
        let check = try check(at: SIMD3(-200, 0, 0))
        #expect(check.look(from: .player, at: Self.target) == .refused)
        #expect(host.fakeStreamer.collision.sightHitCalls.isEmpty)
    }

    @Test func aTargetThatIsNotLoadedIsNotSeenWhileItIsInMemory() throws {
        let check = try check(at: SIMD3(200, 0, 0))
        host.fakeStreamer.referenceEntryKeyResult = nil
        #expect(check.look(from: .player, at: Self.target) == .refused)
        #expect(check.look(from: .player, at: Self.guardKey) == .unavailable)
        #expect(check.look(from: Self.guardKey, at: .player) == .unavailable)
    }

    @Test func anNPCAnswersFromItsDetectionOfAnActorOnly() throws {
        let runtime = FakePerceptionRuntimePort()
        host.fakePerception.runtime = runtime
        let check = try check(at: SIMD3(200, 0, 0))
        #expect(check.look(from: Self.guardKey, at: Self.target) == .unavailable)
        #expect(check.look(from: Self.guardKey, at: .player) == .checked(false))
        runtime.hasInSightResult = true
        #expect(check.look(from: Self.guardKey, at: .player) == .checked(true))
    }

    /// The player also sees an actor that its own detection check found.
    @Test func aHiddenActorThatThePlayerDetectsIsSeen() throws {
        let runtime = FakePerceptionRuntimePort()
        host.fakePerception.runtime = runtime
        host.fakeStreamer.collision.sightHitResult = Self.wall
        let entry = try RuntimeReferenceEntry(
            key: Self.target, formID: Self.targetID, isPersistent: true,
            record: .actor(placedActor(position: SIMD3(200, 0, 0)))
        )
        host.fakeStreamer.referenceEntryKeyResult = entry
        references.index = RuntimeReferenceIndex(entries: [entry])
        let check = ScriptSightCheck(game: host, state: state, bridge: PapyrusWorldStateBridge(
            worldState: WorldStateStore(), references: references
        ))
        #expect(check.look(from: .player, at: Self.target) == .checked(false))
        runtime.detectsResult = true
        #expect(check.look(from: .player, at: Self.target) == .checked(true))
    }
}
