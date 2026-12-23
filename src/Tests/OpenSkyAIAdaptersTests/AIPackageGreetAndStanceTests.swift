// A package's greeting, and the hands of an actor whose package puts its weapons away.

import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AIPackageGreetAndStanceTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    @Test func aForcedGreetingAsksForItsTopic() {
        let topic = Package.GreetingTopic.topic(FormID(0x40))
        #expect(adapter.worlds
            .packageAction(.forceGreet(topic: topic), actor: Self.actor) == .done)
        #expect(host.fakeDialogueMenu.forceGreetCalls.map(\.speaker) == [Self.actor])
        #expect(host.fakeDialogueMenu.forceGreetCalls.map(\.topic) == [topic])
    }

    /// The actor waits while the player is in a conversation, and until its own line ended.
    @Test func aForcedGreetingWaitsForTheOpenConversationAndTheActorsLine() {
        host.fakeDialogueMenu.isOpen = true
        let greet = PackageAction.forceGreet(topic: nil)
        #expect(adapter.worlds
            .packageAction(greet, actor: Self.actor) == .retry(afterSeconds: 0))
        host.fakeDialogueMenu.isOpen = false
        host.fakeAudio.isSpeakingResult = true
        #expect(adapter.worlds
            .packageAction(greet, actor: Self.actor) == .retry(afterSeconds: 0))
        #expect(host.fakeDialogueMenu.forceGreetCalls.isEmpty)
        #expect(host.fakeDialogueMenu.closeCallCount == 0)
    }

    /// The actor waits while the player works at a bench or rides a flying mount.
    @Test func aForcedGreetingWaitsForTheBenchAndTheFlyingMount() {
        let greet = PackageAction.forceGreet(topic: nil)
        func asks() -> PackageActionResult {
            adapter.worlds.packageAction(greet, actor: Self.actor)
        }
        host.fakeInventory.isCrafting = true
        #expect(asks() == .retry(afterSeconds: 0))
        host.fakeInventory.isCrafting = false
        let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        host.fakeMountWorld.flyingMounts = [dragon]
        #expect(asks() == .retry(afterSeconds: 0))
        host.fakeMountWorld.flyingMounts = []
        #expect(asks() == .done)
    }

    /// Both weapons and the shield leave the hands; with no fight loop no best weapon is given.
    @Test func emptyHandsTakesOffTheWeaponsAndTheShield() {
        let items = FakeInventoryScriptItemsPort()
        items.scriptEquippedWeaponResult = .some(.some(FormID(0x10)))
        items.scriptEquippedShieldResult = .some(.some(FormID(0x11)))
        items.scriptUnequipItemResult = InventoryResult(true)
        host.fakeInventory.scriptItems = items
        host.fakeInventoryWorld.runResult = true
        #expect(adapter.worlds.packageAction(.emptyHands, actor: Self.actor) == .done)
        #expect(items.scriptUnequipItemCalls.map(\.item) == [
            FormID(0x10), FormID(0x10), FormID(0x11)
        ])
        #expect(host.fakeInventoryWorld.runCallCount == 3, "the body shows the empty hands")
        #expect(adapter.worlds.packageAction(.equipBestWeapon, actor: Self.actor) == .failed)
    }
}
