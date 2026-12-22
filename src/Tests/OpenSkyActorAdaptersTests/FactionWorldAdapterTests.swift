// The faction adapter hands a reset of an actor's stored reactions to detection.

import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkySessionTesting
import Testing

@MainActor
struct FactionWorldAdapterTests {
    @Test func anActorThatIsAskedDetectsAgain() {
        let perception = FakePerceptionPort()
        let adapter = FactionWorldAdapter(FactionWorldDependencies(
            factions: { preconditionFailure("detection needs no faction rules") },
            perception: { perception }, actors: FakeActorWorldPort(), streamer: { nil }
        ))
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
        adapter.detectAgain(actor)
        #expect(perception.detectAgainCalls == [actor])
    }
}
