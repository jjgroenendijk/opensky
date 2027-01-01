// The faction adapter hands a reset of an actor's stored reactions to detection.

import OpenSkyActorAdapters
import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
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

extension FactionWorldAdapterTests {
    /// Only a package with the flag lets its actor warn a stranger.
    @Test(arguments: [(UInt16(0x40), false), (0, true)])
    func aPackageDecidesAboutWarnings(flags: UInt16, stops: Bool) throws {
        let packages = FakePackagePort()
        let clock = GameClock()
        let adapter = FactionWorldAdapter(FactionWorldDependencies(
            factions: { preconditionFailure("these reads need no faction rules") },
            perception: { preconditionFailure("these reads need no detection") },
            magic: { preconditionFailure("these reads need no magic") },
            combat: { preconditionFailure("these reads need no combat") },
            actorValues: { preconditionFailure("these reads need no actor values") },
            packages: { packages }, clock: { clock }, actors: FakeActorWorldPort(),
            streamer: { nil }
        ))
        let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
        #expect(!adapter.packageStopsWarnings(of: actor), "it runs no package")
        let package = try PackageRuntimeFixture.package(id: 0x101, interruptFlags: flags)
        let runtime = FakeActorPackageRuntimePort()
        runtime.currentPackageResult = ResolvedPackage(
            package: package, templateChain: [], procedure: .sandbox, ridesHorse: false,
            definition: package, tree: PackageProcedureTree(single: .sandbox)
        )
        packages.runtime = runtime
        #expect(adapter.packageStopsWarnings(of: actor) == stops)
        #expect(adapter.gameClock?.daysPassed == clock.daysPassed)
    }
}
