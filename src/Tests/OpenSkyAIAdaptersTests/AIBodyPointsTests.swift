// Where the AI adapters find the body points of the player and of an NPC.
// Rules: docs/skyrim/ai/body-points.md.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct AIBodyPointsTests {
    private static let actor = ReferenceKey.plugin(name: "Skyrim.esm", objectID: 0x41)
    private static let feet = SIMD3<Float>(100, 0, 0)

    private let host = AIHost()
    private let points: AIBodyPointsAdapter

    init() {
        points = AIBodyPointsAdapter(game: host)
    }

    private func place() throws {
        let fields = ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
            + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x41, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x41), isPersistent: true, record: .actor(actor)
        )
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: Self.feet, rotation: .zero, scale: 2
        )
    }

    /// The default record, whose head and torso parts name a bone each.
    private func loadBodyParts() throws {
        func part(_ node: String, type: UInt8) -> Data {
            ESMFixture.field("BPNN", ESMFixture.zstring("Other"))
                + ESMFixture.field("BPNT", ESMFixture.zstring(node))
                + ESMFixture.field("BPND", Data([0, 0, 0, 0, 0, type]) + Data(count: 78))
        }
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "BPTD", formID: 0x1D, data: part("Spine2", type: 0) + part("Head", type: 1)
        )])
        let records = FakeAIRecords()
        records.presentationRecords = PresentationRecordStore(plugins: [("Skyrim.esm", file)])
        records.actorValueBaselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [:], leveledActors: [:]), races: [:],
            pluginName: "Skyrim.esm"
        ))
        host.aiRecords = records
    }

    private static func bone(at position: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(position, 1)
        return matrix
    }

    @Test func anActorWithoutItsModelUsesTheHumanBox() {
        let body = points.points(of: Self.actor, feet: Self.feet)
        #expect(body.eye == Self.feet + SIMD3(0, 0, 118))
        #expect(body.middle == Self.feet + SIMD3(0, 0, 64))
    }

    @Test func theSkeletonBoxAndTheScaleSetTheHeights() throws {
        try place()
        host.fakeStreamer.actors.skeletonHalfExtentsResult = SIMD3(20, 20, 50)
        #expect(points.points(of: Self.actor, feet: Self.feet).middle.z == 100)
        #expect(points.points(of: Self.actor, feet: Self.feet).eye.z == 236)
        host.fakeActorWorld.isSneakingResult = true
        #expect(abs(points.points(of: Self.actor, feet: Self.feet).middle.z - 57) < 1e-3)
    }

    @Test func thePoseGivesTheHeadAndTheTorso() throws {
        try place()
        try loadBodyParts()
        host.poses[Self.actor] = [
            "Head": Self.bone(at: SIMD3(0, 0, 60)), "Spine2": Self.bone(at: SIMD3(0, 0, 40))
        ]
        let body = points.points(of: Self.actor, feet: Self.feet)
        #expect(simd_distance(body.eye, SIMD3(100, 0, 120)) < 1e-3)
        #expect(simd_distance(body.upper, SIMD3(100, 0, 120)) < 1e-3)
        #expect(simd_distance(body.middle, SIMD3(100, 0, 80)) < 1e-3)
    }

    /// The third-person pivot is the eye height, and sneaking lowers it.
    @Test func thePlayerWithoutABodyModelUsesItsPivotHeight() {
        let session = FakeGameSessionPort()
        session.rigs.thirdPersonPivotResult = Self.feet + SIMD3(0, 0, 121)
        host.gameSession = session
        let status = session.locomotion.status
        status.feetPosition = Self.feet
        status.gaitValue = NamedGait.gait("walk")
        #expect(points.playerPoints(status: status).eye == Self.feet + SIMD3(0, 0, 121))
        #expect(points.playerPoints(status: status).middle == Self.feet + SIMD3(0, 0, 64))
        status.gaitValue = NamedGait.gait("sneak")
        #expect(abs(points.playerPoints(status: status).eye.z - 121 * 0.57) < 1e-3)
    }

    @Test func thePlayersBodyGivesItsBonesAndItsScale() throws {
        try loadBodyParts()
        let body = FakePlayerBodyPort()
        var toWorld = matrix_identity_float4x4 * 2
        toWorld.columns.3 = SIMD4(Self.feet, 1)
        body.transform = toWorld
        body.animation.animatedBonesByName = [
            "Head": Self.bone(at: SIMD3(0, 0, 60)), "Spine2": Self.bone(at: SIMD3(0, 0, 40))
        ]
        let session = FakeGameSessionPort()
        session.rigs.playerBody = body
        session.locomotion.status.feetPosition = Self.feet
        session.locomotion.status.gaitValue = NamedGait.gait("walk")
        host.gameSession = session
        let result = points.playerPoints(status: session.locomotion.status)
        #expect(result.eye == Self.feet + SIMD3(0, 0, 120))
        #expect(result.middle == Self.feet + SIMD3(0, 0, 80))
        #expect(abs(result.lower.z - 256 * 0.15) < 1e-3)
    }

    /// The aim of a spell or an arrow reads the points of a loaded actor.
    @Test func theSessionReadsTheBodyPointsOfALoadedActor() {
        let worlds = AIWorldAdapter(game: host, stage: nil).worlds
        #expect(worlds.bodyPoints(of: Self.actor) == nil)
        #expect(worlds.bodyPoints(of: .player) == nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: Self.feet
        )
        #expect(worlds.bodyPoints(of: Self.actor) == points.points(of: Self.actor, feet: Self.feet))
    }

    /// A wall between the eyes and every body point hides an actor.
    @Test func aClearLineNeedsTwoLoadedActorsAndNoWall() {
        let body = FakePlayerBodyPort()
        body.transform = matrix_identity_float4x4
        body.animation.animatedBonesByName = [:]
        let session = FakeGameSessionPort()
        session.rigs.playerBody = body
        session.locomotion.status.feetPosition = Self.feet + SIMD3(500, 0, 0)
        session.locomotion.status.gaitValue = NamedGait.gait("walk")
        host.gameSession = session
        let worlds = AIWorldAdapter(game: host, stage: nil).worlds
        #expect(!worlds.hasClearLine(from: .player, toBodyOf: Self.actor))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: Self.feet
        )
        #expect(worlds.hasClearLine(from: .player, toBodyOf: Self.actor))
        host.fakeStreamer.collision.staticCollisionBlocksResult = true
        #expect(!worlds.hasClearLine(from: .player, toBodyOf: Self.actor))
    }

    /// The shooter's combat target is aimed at where its newest check saw it, else in the
    /// middle. Another actor is aimed at in the upper point, and a large blast goes low.
    @Test func anNPCAimsByWhatItSeesOfItsCombatTarget() {
        let worlds = AIWorldAdapter(game: host, stage: nil).worlds
        let shooter = ReferenceKey.plugin(name: "base.esm", objectID: 0x99)
        func aim(low: Bool = false) -> SIMD3<Float>? {
            worlds.combatAimPoint(at: Self.actor, by: shooter, aimsLow: low)
        }
        #expect(aim() == nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: Self.feet
        )
        let body = points.points(of: Self.actor, feet: Self.feet)
        let perception = FakePerceptionRuntimePort()
        host.fakePerception.runtime = perception
        perception.clearSightPointResult = .lower
        #expect(aim() == body.upper)
        let loop = FakeCombatLoopRuntimePort()
        host.fakeCombat.loop = loop
        loop.combatTargetResult = Self.actor
        #expect(aim() == body.lower)
        func drifts() -> [SIMD3<Float>] {
            worlds.combatAimDrifts(at: Self.actor, by: shooter)
        }
        #expect(drifts() == [body.middle - body.lower])
        perception.clearSightPointResult = .middle
        #expect(drifts() == [body.upper - body.middle, body.lower - body.middle])
        #expect(perception.clearSightPointCalls.last?.observer == shooter)
        perception.clearSightPointResult = nil
        #expect(aim() == body.middle)
        #expect(drifts().isEmpty)
        #expect(aim(low: true) == body.lower)
    }

    /// A light level of 100 stands in without a renderer: 100 × 0.5 outdoors.
    @Test func getLightLevelIsZeroForAnActorThatIsNotLoaded() {
        let adapter = AIWorldAdapter(game: host, stage: nil)
        #expect(adapter.worlds.scriptLightLevel(of: Self.actor) == 0)
        #expect(adapter.worlds.scriptLightLevel(of: .player) == 0)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: Self.feet
        )
        #expect(adapter.worlds.scriptLightLevel(of: Self.actor) == 50)
        host.gameSession = FakeGameSessionPort()
        #expect(adapter.worlds.scriptLightLevel(of: .player) == 50)
    }
}
