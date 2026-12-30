// `PlayGamebryoAnimation` reaches the node controllers of a resident reference only.

@testable import OpenSkyActorAdapters
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct GamebryoAnimationAdapterTests {
    private let host = ActorHost()
    private static let lever = ReferenceKey.generated(7)

    @Test func aResidentReferencePlaysItsSequence() throws {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        #expect(objects.playGamebryoAnimation(
            "Open", on: Self.lever, startOver: false, easeIn: 0
        ) == .noModel)

        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.lever, formID: FormID(0x4321), isPersistent: false,
            record: .actor(placedActor())
        )
        host.fakeNodeControllers.playGamebryoSequenceResult = .played
        #expect(objects.playGamebryoAnimation(
            "Open", on: Self.lever, startOver: true, easeIn: 0.5
        ) == .played)
        let call = try #require(host.fakeNodeControllers.playGamebryoSequenceCalls.first)
        #expect(call.name == "Open")
        #expect(call.reference == 0x4321)
        #expect(call.startOver)
        #expect(call.easeIn == 0.5)
    }

    @Test func aHitShaderKeyStartsGetHitAtTheReferencesDistance() throws {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        let session = FakeGameSessionPort()
        host.gameSession = session
        host.fakeStreamer.referenceEntryFormIDResult = try RuntimeReferenceEntry(
            key: Self.lever, formID: FormID(0x4321), isPersistent: false,
            record: .actor(placedActor(position: SIMD3(300, 400, 0)))
        )
        #expect(objects.referenceKey(of: 0x4321) == Self.lever)
        objects.nodeSequencePassed(textKey: "Enum: HitShader", reference: 0x4321)
        objects.nodeSequencePassed(textKey: "SoundPlay.Thud", reference: 0x4321)
        objects.run([.textKey("enum: hitshader 2", reference: 0x4321)])
        let calls = host.fakeCombatWorld.startHitShaderCalls
        #expect(calls.map(\.reference) == [Self.lever, Self.lever])
        #expect(calls.map(\.distance) == [500, 500])
    }
}
