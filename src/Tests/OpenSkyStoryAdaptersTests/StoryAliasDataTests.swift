// A quest alias gives its reference factions, spells, and items on entering and takes
// the factions and spells back on leaving. See docs/skyrim/quests/state.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldState
import Testing

@MainActor
struct StoryAliasDataTests {
    private let host = StoryHost()
    private let adapter: StoryWorldAdapter
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let items = FakeInventoryScriptItemsPort()
    private static let reference = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let faction = ResolvedFormID(plugin: "base.esm", objectID: 0x30)
    private static let spell = ResolvedFormID(plugin: "base.esm", objectID: 0x31)
    private static let item = ResolvedFormID(plugin: "base.esm", objectID: 0x32)

    init() {
        adapter = StoryWorldAdapter(
            game: host,
            stage: nil,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        bridge.formIDResolver = FormIDResolver(pluginName: "base.esm", masters: [])
        host.fakeScripts.bridge = bridge
        host.fakeInventory.scriptItems = items
    }

    private static func change(entered: Bool) -> QuestAliasDataChange {
        QuestAliasDataChange(
            reference: reference,
            entered: entered,
            factions: [faction],
            spells: [spell],
            items: entered ? [.init(item: item, count: 2)] : []
        )
    }

    @Test func enteringAnAliasGivesItsFactionsSpellsAndItems() {
        adapter.giveAliasData([Self.change(entered: true)])

        #expect(bridge.addToFactionCalls.map(\.faction) == [ReferenceKey(resolved: Self.faction)])
        #expect(bridge.addToFactionCalls.map(\.actor) == [Self.reference])
        #expect(bridge.addSpellCalls.map(\.spell) == [ReferenceKey(resolved: Self.spell)])
        #expect(items.scriptAddItemCalls.map(\.item) == [FormID(0x32)])
        #expect(items.scriptAddItemCalls.map(\.count) == [2])
        #expect(bridge.removeFromFactionCalls.isEmpty)
    }

    @Test func leavingAnAliasTakesItsFactionsAndSpells() {
        adapter.giveAliasData([Self.change(entered: false)])

        #expect(bridge.removeFromFactionCalls.map(\.actor) == [Self.reference])
        #expect(bridge.removeSpellCalls.map(\.spell) == [ReferenceKey(resolved: Self.spell)])
        #expect(bridge.addToFactionCalls.isEmpty)
        #expect(items.scriptAddItemCalls.isEmpty)
    }

    @Test func withoutAScriptBridgeNothingIsGiven() {
        host.fakeScripts.bridge = nil
        adapter.giveAliasData([Self.change(entered: true)])
        #expect(items.scriptAddItemCalls.isEmpty)
    }

    /// A stored alias object is the reference's base, the NPC that owns a leveled actor's
    /// name, or the player's own base.
    @Test func anAliasStoresTheBaseObjectOfItsReference() {
        bridge.baseObjectResult = FormID(0x40)
        #expect(adapter.aliasBaseObject(of: Self.reference) == FormID(0x40))
        let menus = FakeMenuWorldPort()
        menus.storedNPCResult = FormID(0x41)
        bridge.menus = menus
        #expect(adapter.aliasBaseObject(of: Self.reference) == FormID(0x41))
        #expect(adapter.aliasBaseObject(of: .player) == FormID(0x7))
        bridge.baseObjectResult = nil
        #expect(adapter.aliasBaseObject(of: Self.reference) == nil)
    }

    /// A script's `SetCleared` marks the location cleared for a location alias's test.
    @Test func aLocationIsClearedWhenAScriptSaysSo() {
        let store = WorldStateStore()
        let location = ResolvedFormID(plugin: "base.esm", objectID: 0x50)
        #expect(!StoryWorldAdapter.isCleared(location, in: store))
        store.set(
            ScriptedReferenceState(flags: [ScriptedStateName.cleared: true]),
            for: ReferenceKey(resolved: location)
        )
        #expect(StoryWorldAdapter.isCleared(location, in: store))
    }

    @Test func theQuestRuntimeStoresBaseObjectsThroughTheAdapter() throws {
        let access = adapter.questAccess(store: WorldStateStore(), quests: .empty, locations: nil)
        let runtime = try #require(access as? QuestRuntime)
        #expect(runtime.aliasBaseObject?(.player) == FormID(0x7))
    }
}
