// `AddBallAndSocket` links two bodies by what each one is: a ragdoll, a loose body, or
// a still reference that can only hold a pin.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ScriptPhysicsLinkTests {
    private let host = ScriptHost()
    private let ragdolls = FakeRagdollRuntimePort()
    private var physics: ScriptPhysicsBindingsAdapter {
        ScriptWorldAdapter(game: host, stage: nil).physicsBindings
    }

    private static let first = PhysicsLinkEnd(reference: .generated(1), node: "NPC Head")
    private static let second = PhysicsLinkEnd(reference: .generated(2), node: "NPC Spine")

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeRagdoll.runtime = ragdolls
    }

    @Test func withoutRagdollsNothingLinks() {
        host.fakeRagdoll.runtime = nil
        #expect(physics.addBallAndSocket(Self.first, Self.second) == .returned(.boolean(false)))
    }

    @Test func twoStillReferencesDoNotLink() {
        #expect(physics.addBallAndSocket(Self.first, Self.second) == .returned(.boolean(false)))
        #expect(ragdolls.addLinkCalls.isEmpty)
    }

    @Test func twoRagdollsLinkInTheRagdollWorld() {
        host.fakeActorWorld.actorValueHolderResult = .player
        ragdolls.ragdollsForConstraintResult = true
        ragdolls.addLinkResult = true
        #expect(physics.addBallAndSocket(Self.first, Self.second) == .returned(.boolean(true)))
        #expect(ragdolls.addLinkCalls.count == 1)
    }

    @Test func anActorWithoutARagdollDoesNotLink() {
        host.fakeActorWorld.actorValueHolderResult = .player
        #expect(physics.addBallAndSocket(Self.first, Self.second) == .returned(.boolean(false)))
    }

    @Test func removingAConstraintAsksBothWorlds() {
        ragdolls.removeConstraintsResult = true
        #expect(physics.removeConstraints(Self.first, Self.second))
        #expect(ragdolls.removeConstraintsCalls.count == 1)
    }

    @Test func aPoseOfAnUnknownReferenceMovesNoCollision() {
        physics.publishTranslations(
            [.generated(5): ReferenceTransformOverride(position: .zero, rotation: .zero)],
            moves: [:]
        )
        #expect(host.fakeStreamer.collision.setScriptedMovesCalls.map(\.count) == [0])
    }

    /// An actor is placed by its mover, upright and with its own scale.
    @Test func aMovedActorStandsAtItsPose() throws {
        let actor = ReferenceKey.generated(5)
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: actor, formID: FormID(0x50), isPersistent: false, record: .actor(placedActor())
        )
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: .zero, rotation: .zero, scale: 2
        )
        let pose = ReferenceTransformOverride(position: SIMD3(1, 2, 3), rotation: SIMD3(1, 1, 0.5))
        physics.publishTranslations([actor: pose], moves: [:])
        #expect(host.fakeStreamer.actors.placeStandingActorCalls.isEmpty)
        let move = try #require(PapyrusTranslation(SavedTranslation(
            from: .init(position: .zero, rotation: .zero),
            to: .init(position: pose.position, rotation: pose.rotation), speed: 100
        )))
        physics.publishTranslations([actor: pose], moves: [actor: move])
        #expect(host.fakeStreamer.actors.placeStandingActorCalls.map(\.transform) == [
            ReferenceTransformOverride(
                position: SIMD3(1, 2, 3), rotation: SIMD3(0, 0, 0.5), scale: 2
            )
        ])
    }
}
