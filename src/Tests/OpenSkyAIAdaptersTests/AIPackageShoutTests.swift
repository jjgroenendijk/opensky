// A Shout package voice casts the highest word of its shout once the actor faces the
// target, and waits and tries again when it cannot (docs/engine/shouts.md).

import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct AIPackageShoutTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let voice = FakeMagicShoutVoicePort()
    private let store: ShoutStore
    private static let dragon = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
    private static let shoutType = Package.Target(rawKind: 2, value: 0x1C, countOrDistance: 0)
    private static let namedShout = Package.Target(
        rawKind: 1, value: ShoutPluginFixture.Form.shout, countOrDistance: 0
    )

    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        host.fakeScripts.bridge = bridge
        store = try ShoutStore(plugins: [("Skyrim.esm", ShoutPluginFixture.plugin())])
        let records = FakeAIRecords()
        records.shoutStore = store
        host.aiRecords = records
        host.fakeMagic.shoutVoice = voice
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.dragon, subject: .generated
        )
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.dragon, feet: .zero, name: "dragon"
        )
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    private func shout(_ selector: Package.Target) -> PackageActionResult {
        adapter.worlds.packageAction(.shout(selector, at: Self.dragon), actor: Self.dragon)
    }

    @Test func theShoutTypeCastsTheHighestWordOfTheFirstShout() {
        voice.npcShoutsResult = Array(store.shouts.values)
        voice.npcShoutResult = true
        #expect(shout(Self.shoutType) == .lasts(seconds: ShoutPackageAim.castSeconds))
        let spell = ReferenceKey.plugin(
            name: "skyrim.esm", objectID: ShoutPluginFixture.Form.spell2
        )
        #expect(voice.npcShoutCalls.map(\.spell) == [spell])
    }

    @Test func aNamedShoutThatCannotStartRetries() {
        #expect(shout(Self.namedShout) == .retry(afterSeconds: ShoutPackageAim.retrySeconds))
        #expect(voice.npcShoutCalls.count == 1)
    }

    @Test func anActorWithNoShoutOrNoTargetFailsOrWaits() {
        #expect(shout(Self.shoutType) == .failed)
        #expect(shout(Package.Target(rawKind: 2, value: 11, countOrDistance: 0)) == .failed)
        host.fakeActorWorld.combatActorResult = nil
        #expect(shout(Self.namedShout) == .retry(afterSeconds: ShoutPackageAim.retrySeconds))
    }
}
