// The faction adapter hands a reset of an actor's stored reactions to detection.

import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct FactionWorldAdapterTests {
    @Test func anActorThatIsAskedDetectsAgain() {
        let perception = FakePerceptionPort()
        let magic = FakeMagicPort()
        let adapter = FactionWorldAdapter(FactionWorldDependencies(
            factions: { preconditionFailure("detection needs no faction rules") },
            perception: { perception }, magic: { magic }, actors: FakeActorWorldPort(),
            streamer: { nil }
        ))
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
        adapter.detectAgain(actor)
        #expect(perception.detectAgainCalls == [actor])
        #expect(!adapter.isCommandedByPlayer(actor))
        magic.commanded = [CommandedActor(
            actor: actor, caster: .player, kind: .summoned, holder: actor, sequence: 1
        )]
        #expect(adapter.isCommandedByPlayer(actor))
    }
}
