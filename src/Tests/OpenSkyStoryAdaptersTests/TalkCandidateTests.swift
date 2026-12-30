// Which actors the crosshair stops at, and what each one offers.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct TalkCandidateTests {
    private let host = StoryHost()
    private let adapter: DialogueWorldAdapter
    private static let speaker = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        adapter = DialogueWorldAdapter(game: host, stage: nil)
    }

    @Test func actorsWithoutAnEntryAreNoTalkCandidates() throws {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.speaker, feet: SIMD3(0, 50, 0))
        ]
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        #expect(adapter.speakers.talkCandidates(along: ray).isEmpty)
        #expect(host.fakeStreamer.referenceEntryKeyCalls == [Self.speaker])
    }

    /// Places the speaker 50 units ahead.
    private func placeSpeaker(isDead: Bool) throws {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.speaker, feet: SIMD3(0, 50, 0), isDead: isDead)
        ]
        let fields = ESMFixture.field("NAME", Data([0x40, 0, 0, 0]))
            + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x41, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.speaker, formID: FormID(0x41), isPersistent: true, record: .actor(actor)
        )
    }

    /// Furniture that disables activation refuses its user, who still stops the pick;
    /// another seat only moves the actor off its controller.
    @Test func anActorInFurnitureThatDisablesActivationIsRefused() throws {
        try placeSpeaker(isDead: false)
        host.fakeRagdollWorld.hitBodiesResult = [Self.body]
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        let standing = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(standing.hitBodies.count == 1)
        #expect(!standing.isOffItsController && !standing.isExtraLarge && !standing.isRefused)
        var seat = FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        func sit() {
            host.fakeFurniture.occupancies = [Self.speaker: FurnitureOccupancy(
                seat: PackageSeat(furniture: .generated(3), index: 0, seat: seat), entry: 1
            )]
        }
        sit()
        let seated = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(seated.isOffItsController && !seated.isRefused)
        seat.rules.disablesActivation = true
        sit()
        #expect(adapter.speakers.talkCandidates(along: ray).first?.isRefused == true)
    }

    /// A script's use names the actor itself, however far away it stands.
    @Test func aScriptsUseFindsTheActorWithoutARay() throws {
        #expect(adapter.speakers.talkCandidate(Self.speaker) == nil)
        try placeSpeaker(isDead: true)
        let found = try #require(adapter.speakers.talkCandidate(Self.speaker))
        #expect(found.reference == FormID(0x41) && found.isDead && !found.isRefused)
        host.fakeMountWorld.riddenMount = Self.speaker
        #expect(adapter.speakers.talkCandidate(Self.speaker) == nil)
    }

    /// The candidate brings its drawn meshes at the place it stands, for the length of the ray.
    @Test func aDrawnActorBringsItsMeshes() throws {
        try placeSpeaker(isDead: false)
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        #expect(adapter.speakers.talkCandidates(along: ray).first?.drawnShapes == nil)
        let playback = FakeActorAnimationPlaybackPort()
        playback.pickShapesResult = [.sphere(BoundingSphere(center: .zero, radius: 5))]
        host.playbacks[Self.speaker] = playback
        #expect(adapter.speakers.talkCandidates(along: ray).first?.drawnShapes?.count == 1)
        #expect(playback.pickShapesCalls.first?.length == ray.maximumDistance)
    }

    /// A hostile actor is offered as any other. One without a use is offered without words.
    @Test func hostilityChangesNoPrompt() throws {
        try placeSpeaker(isDead: false)
        host.fakeFactions.hostilityResult = .hostile
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        #expect(adapter.speakers.talkCandidates(along: ray).first?.hidesPrompt == false)
        var silent = ScriptedReferenceState()
        silent.setFlag(ScriptedStateName.pcDialogue, false)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = silent
        host.fakeScripts.bridge = bridge
        #expect(adapter.speakers.talkCandidates(along: ray).first?.hidesPrompt == true)
        host.fakePlayer.isSneaking = true
        let sneaked = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(!sneaked.hidesPrompt && sneaked.opensPockets)
    }

    /// Only a fight with the player hides the words, and a script may allow them again.
    @Test func anActorThatFightsThePlayerHasNoPrompt() throws {
        try placeSpeaker(isDead: false)
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        let loop = FakeCombatLoopRuntimePort()
        host.fakeCombat.loop = loop
        loop.targets = [Self.speaker: .generated(9)]
        #expect(adapter.speakers.talkCandidates(along: ray).first?.fightsPlayer == false)
        loop.targets = [Self.speaker: .player]
        #expect(adapter.speakers.talkCandidates(along: ray).first?.fightsPlayer == true)
        var kneeling = ScriptedReferenceState()
        kneeling.setFlag(ScriptedStateName.bleedoutDialogue, true)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = kneeling
        host.fakeScripts.bridge = bridge
        #expect(adapter.speakers.talkCandidates(along: ray).first?.fightsPlayer == false)
    }

    /// A summon shows its owner and its name, and no verb.
    @Test func aCommandedActorNamesItsOwner() throws {
        try placeSpeaker(isDead: false)
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        let plain = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(plain.fixedPrompt == nil)
        host.fakeWorldState.componentResult = PlayerIdentityState(
            race: FormID(1), isFemale: false, name: "Prisoner"
        )
        host.fakeMagic.commanded = [CommandedActor(
            actor: Self.speaker, caster: .player, kind: .summoned, holder: .player, sequence: 1
        )]
        let summon = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(summon.fixedPrompt == "Prisoner's \(plain.name)")
    }

    /// The mount the player rides is a part of the player to the pick.
    @Test func theRiddenMountIsNoCandidate() throws {
        try placeSpeaker(isDead: false)
        host.fakeMountWorld.riddenMount = Self.speaker
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        #expect(adapter.speakers.talkCandidates(along: ray).isEmpty)
    }

    /// A dead actor is searched instead: no talk check, and no pockets.
    @Test func aDeadActorIsASearchCandidate() throws {
        try placeSpeaker(isDead: true)
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        let candidate = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(candidate.isDead && candidate.isOffItsController)
        #expect(!candidate.opensPockets && !candidate.hidesPrompt)
    }

    /// The pick does not meet the hit bodies of a race with `DATA` flag `0x40000` while the
    /// actor lives.
    @Test func aRaceOffTheControllerLayerIsPickedByItsControllerOnly() throws {
        var data = Data(count: 0x20)
        data.appendUInt32(0x40000)
        data.append(Data(count: 128 - data.count))
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x12E82, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
        host.fakeRagdollWorld.hitBodiesResult = [Self.body]
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 1, 0)))
        try placeSpeaker(isDead: false)
        let living = try #require(adapter.speakers.talkCandidates(along: ray).first)
        #expect(living.hitBodies.isEmpty && !living.exactShapes.isEmpty)
        try placeSpeaker(isDead: true)
        #expect(adapter.speakers.talkCandidates(along: ray).first?.hitBodies.count == 1)
    }

    private static let body = StaticCollisionShape(
        reference: FormID(0x41), transform: matrix_identity_float4x4,
        geometry: .sphere(radius: 8),
        bounds: ModelBounds(min: SIMD3(repeating: -8), max: SIMD3(repeating: 8))
    )
}
