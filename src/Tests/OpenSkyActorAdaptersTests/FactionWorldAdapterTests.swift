// The faction adapter hands a reset of an actor's stored reactions to detection.

import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkyGameData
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
            perception: { perception }, magic: { magic },
            combat: { preconditionFailure("detection needs no combat") },
            actorValues: { preconditionFailure("detection needs no actor values") },
            packages: { preconditionFailure("detection needs no packages") },
            clock: { nil }, actors: FakeActorWorldPort(), streamer: { nil }
        ))
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
        adapter.detectAgain(actor)
        #expect(perception.detectAgainCalls == [actor])
        #expect(adapter.commander(of: actor) == nil)
        magic.commanded = [CommandedActor(
            actor: actor, caster: .player, kind: .summoned, holder: actor, sequence: 1
        )]
        #expect(adapter.commander(of: actor) == .player)
    }

    @Test func itReadsWhomAnActorFightsAndWhetherItIsAChild() {
        let combat = FakeCombatPort()
        let actorValues = FakeActorValuePort()
        let actors = FakeActorWorldPort()
        let adapter = FactionWorldAdapter(FactionWorldDependencies(
            factions: { preconditionFailure("these reads need no faction rules") },
            perception: { preconditionFailure("these reads need no detection") },
            magic: { preconditionFailure("these reads need no magic") },
            combat: { combat }, actorValues: { actorValues },
            packages: { preconditionFailure("these reads need no packages") },
            clock: { nil }, actors: actors, streamer: { nil }
        ))
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
        #expect(adapter.combatTargets(of: actor).isEmpty)
        let loop = FakeCombatLoopRuntimePort()
        loop.combatTargetsResult = [.player]
        combat.loop = loop
        #expect(adapter.combatTargets(of: actor) == [.player])
        #expect(loop.combatTargetsCalls == [actor])

        let runtime = FakeActorValueRuntimePort()
        runtime.baselineResult = ActorValueBaseline(
            maximums: .zero, regenPercentPerSecond: .zero, isChild: true
        )
        actorValues.runtime = runtime
        #expect(!adapter.isChild(actor), "it is not loaded")
        actors.actorValueHolderResult = .player
        #expect(adapter.isChild(actor))
    }
}
