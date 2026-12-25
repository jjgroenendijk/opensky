// The weapon a UseWeapon package takes, and the attack it asks the fight loop for
// (docs/skyrim/ai/use-weapon-procedure.md).

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageWeaponTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let target = PackageRuntimeFixture.key(0x501)
    private static let sword = FormID(0x40)
    private static let axe = FormID(0x41)
    private static let cup = FormID(0x42)
    private static let staff = FormID(0x43)
    private static let anyMelee = Package.Target(rawKind: 2, value: 19, countOrDistance: 0)

    private let host = AIHost()
    private let loop = FakeCombatLoopRuntimePort()
    private let items = FakeInventoryScriptItemsPort()
    private let adapter: AIWorldAdapter

    init() throws {
        let weapons = [(Self.sword, 1), (Self.axe, 1), (Self.staff, 8)].map { id, type in
            ESMFixture.record(
                "WEAP", formID: id.rawValue, data: ESMFixture.field(
                    "DATA", InventoryFixture.weaponData(value: 1, weight: 1, damage: 7)
                ) + ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                    animation: UInt8(type), speed: 1, reach: 1, flags: 0
                ))
            )
        }.reduce(Data(), +)
        let cups = ESMFixture.record("MISC", formID: Self.cup.rawValue, data: Data())
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("WEAP", contents: weapons)
                + ESMFixture.topGroup("MISC", contents: cups)
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)])
        )
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory.baselinesValue = InventoryBaselineResolver.build(from: file)
        runtime.inventory.inventoryResult = ReferenceInventoryState(stacks: [
            InventoryStack(item: Self.cup, count: 1), InventoryStack(item: Self.axe, count: 1),
            InventoryStack(item: Self.sword, count: 1)
        ])
        host.fakeInventory.runtime = runtime
        host.fakeInventory.scriptItems = items
        host.fakeInventoryWorld.runResult = true
        host.fakeStreamer.residents.inventoryHolderResult = InventoryHolder(
            key: Self.actor, owner: .actor(base: FormID(0x600))
        )
        host.fakeAiWorld.bodyPointsResult = ActorBodyPoints(
            ActorBodyPoints.Body(feet: SIMD3(100, 0, 0), eyeHeight: 118, fullHeight: 128)
        )
        host.fakeCombat.loop = loop
        items.scriptEquippedWeaponResult = .some(nil)
        items.scriptEquipItemResult = InventoryResult(true)
        items.scriptUnequipItemResult = InventoryResult(true)
        items.scriptItemCountResult = 1
        loop.useWeaponResult = .goesOn
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    private func use(
        _ weapon: Package.Target?, change: (inout PackageWeaponUse) -> Void = { _ in }
    ) -> PackageActionResult {
        var use = PackageWeaponUse(weapon: weapon, target: Self.target)
        change(&use)
        return adapter.worlds.packageAction(.useWeapon(use), actor: Self.actor)
    }

    private static func form(_ id: FormID) -> Package.Target {
        Package.Target(rawKind: 1, value: id.rawValue, countOrDistance: 0)
    }

    @Test func anObjectTypeTakesTheItemInTheHandAndElseTheFirstThatFits() {
        #expect(use(Self.anyMelee) == .retry(afterSeconds: 0))
        #expect(items.scriptEquipItemCalls.map(\.item) == [Self.sword])
        items.scriptEquippedWeaponResult = .some(.some(Self.axe))
        #expect(use(Self.anyMelee) == .retry(afterSeconds: 0))
        #expect(items.scriptEquipItemCalls.count == 1)
        #expect(loop.useWeaponCalls.map(\.actor) == [Self.actor, Self.actor])
        loop.useWeaponResult = .counted
        #expect(use(Self.anyMelee) == .done)
    }

    @Test func aFormTheActorLacksFailsAndAThingThatIsNoWeaponWaits() {
        #expect(use(Self.form(Self.sword)) == .retry(afterSeconds: 0))
        #expect(items.scriptEquipItemCalls.map(\.item) == [Self.sword])
        items.scriptItemCountResult = 0
        #expect(use(Self.form(Self.axe)) == .failed)
        loop.useWeaponCalls = []
        #expect(use(Self.form(Self.cup)) == .retry(afterSeconds: 0))
        #expect(loop.useWeaponCalls.isEmpty)
        #expect(use(nil) == .failed)
        #expect(use(Self.anyMelee) { $0.target = nil } == .failed)
    }

    @Test func typeEighteenFightsWithFistsAndKindSixWithTheItemInTheHand() {
        let fists = Package.Target(rawKind: 2, value: 18, countOrDistance: 0)
        let held = Package.Target(rawKind: 6, value: 0, countOrDistance: 0)
        #expect(use(held) == .failed)
        items.scriptEquippedWeaponResult = .some(.some(Self.sword))
        #expect(use(held) == .retry(afterSeconds: 0))
        #expect(items.scriptUnequipItemCalls.isEmpty)
        #expect(use(fists) == .retry(afterSeconds: 0))
        #expect(items.scriptUnequipItemCalls.map(\.item) == [Self.sword])
    }

    @Test func aSeatedActorGetsUpFirst() {
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(
            seat: PackageSeat(
                furniture: Self.target, index: 0,
                seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
            ),
            entry: 1
        )
        #expect(use(Self.anyMelee) == .retry(afterSeconds: 0))
        #expect(host.fakeFurniture.standCalls.count == 1)
        #expect(loop.useWeaponCalls.isEmpty)
    }

    @Test func aPursuitLooksAtItsTargetAndLetsGo() {
        #expect(adapter.worlds.packageAction(.lookAt(Self.target), actor: Self.actor) == .done)
        #expect(adapter.worlds.packageAction(.endLook(Self.target), actor: Self.actor) == .done)
        #expect(host.fakeHeadTracking.setLookCalls.map(\.slot) == [.actor])
        #expect(host.fakeHeadTracking.clearLookCalls.map(\.slot) == [.actor])
    }

    @Test func theHeadLetsGoAtTheEnd() {
        _ = use(Self.anyMelee) { $0.headtracks = true }
        var ended = PackageWeaponUse(weapon: nil, target: Self.target)
        ended.headtracks = true
        #expect(adapter.worlds.packageAction(.endWeaponUse(ended), actor: Self.actor) == .done)
        #expect(host.fakeHeadTracking.setLookCalls.map(\.slot) == [.exact])
        #expect(host.fakeHeadTracking.clearLookCalls.map(\.slot) == [.exact])
        #expect(loop.endWeaponUseCalls == [Self.actor])
    }

    @Test func aStaffLeavesTheHandAfterTheLastCountedBarrage() {
        func attack(isLast: Bool) -> PackageActionResult? {
            var use = PackageWeaponUse(
                weapon: Package.Target(rawKind: 6, value: 0, countOrDistance: 0),
                target: Self.target
            )
            use.isLast = isLast
            return adapter.worlds.packageAction(.useWeapon(use), actor: Self.actor)
        }
        items.scriptEquippedWeaponResult = .some(.some(Self.staff))
        #expect(attack(isLast: true) == .retry(afterSeconds: 0))
        loop.useWeaponResult = .counted
        #expect(attack(isLast: false) == .done)
        #expect(items.scriptUnequipItemCalls.isEmpty)
        #expect(attack(isLast: true) == .done)
        #expect(items.scriptUnequipItemCalls.map(\.item) == [Self.staff])
        items.scriptEquippedWeaponResult = .some(.some(Self.sword))
        #expect(attack(isLast: true) == .done)
        #expect(items.scriptUnequipItemCalls.count == 1, "a sword stays in the hand")
    }
}
