// What an actor eats, and the real food it uses up
// (docs/skyrim/ai/sandbox.md#the-eat-procedure).

import Foundation
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageFoodTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let potion = FormID(0x40)
    private static let stew = FormID(0x41)
    private static let anyFood = Package.Target(rawKind: 2, value: 15, countOrDistance: 0)

    private let host = AIHost()
    private let runtime = FakeWorldItemRuntimePort()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let idles = FakeIdlePort()
    private let magic = FakeMagicItemUsePort()
    private let adapter: AIWorldAdapter

    init() throws {
        let records = [(Self.potion, UInt32(0)), (Self.stew, 2)].map { id, flags in
            ESMFixture.record(
                "ALCH", formID: id.rawValue,
                data: ESMFixture.field("EDID", ESMFixture.zstring("Food\(id.rawValue)"))
                    + ESMFixture.field("ENIT", InventoryFixture.enitData(value: 1, flags: flags))
            )
        }.reduce(Data(), +)
        runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(from: ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("ALCH", contents: records)
        ))
        runtime.inventory.inventoryResult = ReferenceInventoryState(stacks: [
            InventoryStack(item: Self.potion, count: 1), InventoryStack(item: Self.stew, count: 2)
        ])
        host.fakeInventory.runtime = runtime
        host.fakeStreamer.residents.inventoryHolderResult = InventoryHolder(
            key: Self.actor, owner: .actor(base: FormID(0x600))
        )
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        host.fakeScripts.bridge = bridge
        idles.furnitureResolution = FurnitureConditionResolution(
            uses: [:], records: [:], isAvailable: true
        )
        host.fakeIdleWorld.idles = idles
        host.fakeMagic.itemUse = magic
        magic.feedResult = true
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    @Test func theFirstMatchingItemIsUsedTwice() {
        #expect(adapter.worlds.packageActorTakesFood(Self.actor, Self.anyFood) == .took(Self.stew))
        #expect(magic.feedCalls.map(\.item) == [Self.stew, Self.stew])
        #expect(bridge.queueItemEatenCalls.map(\.item) == [Self.stew], "only the first use")
        let named = Package.Target(rawKind: 1, value: 0x40, countOrDistance: 0)
        #expect(adapter.worlds.packageActorTakesFood(Self.actor, named) == .took(Self.potion))
    }

    @Test func aWalkingActorDoesNotEatYet() {
        host.fakeStreamer.actors.isActorWalkingResult = true
        #expect(adapter.worlds.packageActorTakesFood(Self.actor, Self.anyFood) == .notYet)
        #expect(magic.feedCalls.isEmpty)
    }

    @Test func withoutAFittingItemThereIsNoFood() {
        let missing = Package.Target(rawKind: 1, value: 0x99, countOrDistance: 0)
        #expect(adapter.worlds.packageActorTakesFood(Self.actor, missing) == .noFood)
        magic.feedResult = false
        #expect(adapter.worlds.packageActorTakesFood(Self.actor, Self.anyFood) == .noFood)
        #expect(bridge.queueItemEatenCalls.isEmpty)
    }

    @Test func aNamedFoodGoesToTheIdleRuntime() {
        idles.eatResult = .plays
        #expect(adapter.worlds.packageActorEats(Self.actor, .form(Self.stew)) == .plays)
        #expect(adapter.worlds.packageActorEats(Self.actor, .defaultFood) == .plays)
        #expect(idles.eatCalls.map(\.food)
            == [ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x41), nil])
    }
}
