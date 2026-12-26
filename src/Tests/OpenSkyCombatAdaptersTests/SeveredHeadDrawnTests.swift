// Whether the scene draws an actor's cut head.

import Foundation
import OpenSkyActorPresentation
import OpenSkyBehavior
@testable import OpenSkyCombatAdapters
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct SeveredHeadDrawnTests {
    private let host = CombatHost()
    private var adapter: RagdollWorldAdapter {
        RagdollWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    /// The body's own playback is not a cut head.
    @Test func aCutHeadIsDrawnOnlyWhileTheSceneHasOne() throws {
        #expect(!adapter.drawsSeveredHead(of: Self.actor))
        let record = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: 0x20,
            data: ESMFixture.field("NAME", Data(count: 4))
                + ESMFixture.field("DATA", Data(count: 24))
        )))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x20), isPersistent: true, record: .actor(record)
        )
        let renderer = try #require(FakeRendererPort())
        host.renderer = renderer
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        let clip = ActorAnimationClip(
            skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
            binding: spline.binding
        )
        let body = ActorAnimationPlayback(actor: FormID(0x20), clip: clip, models: [])
        renderer.scene = RenderScene(instances: [], animations: [body])
        #expect(!adapter.drawsSeveredHead(of: Self.actor))
        let head = ActorAnimationPlayback(
            actor: FormID(0x20), clip: clip, models: [], posesSeveredHead: true
        )
        renderer.scene = RenderScene(instances: [], animations: [body, head])
        #expect(adapter.drawsSeveredHead(of: Self.actor))
    }
}
