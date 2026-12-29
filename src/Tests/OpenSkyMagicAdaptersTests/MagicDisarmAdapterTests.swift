// What the Disarm effect reads of its target, and where the weapon falls
// (docs/skyrim/magic/world-effects.md#disarm).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct MagicDisarmAdapterTests {
    private typealias Fixture = InventoryBaselineFixture
    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private let host = MagicHost()
    private let loop = FakeCombatLoopRuntimePort()
    private let residents = FakeCellStreamerResidentsPort()
    private var adapter: MagicDisarmAdapter {
        MagicDisarmAdapter(game: host)
    }

    init() throws {
        let inventory = FakeInventoryRuntimePort()
        inventory.baselinesValue = try Fixture.resolver()
        let items = FakeWorldItemRuntimePort()
        items.inventory = inventory
        host.fakeInventory.runtime = items
        host.fakeInventory.itemConditions.conditionEquipmentResult = ActorEquipmentFacts(
            rightWeapon: EquippedWeaponFacts(
                item: Fixture.sword, animationType: .oneHandSword, skill: nil
            )
        )
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.foe, subject: .actor(base: FormID(0x30))
        )
        host.fakeCombat.loop = loop
        host.fakeStreamer.residents = residents
        residents.inventoryHolderResult = InventoryHolder(
            key: Self.foe, owner: .actor(base: FormID(0x30))
        )
        host.fakeStreamer.cellLocationResult = .interior(FormID(1))
        var hand = matrix_identity_float4x4
        hand.columns.3 = SIMD4(10, 20, 30, 1)
        host.fakeEffectsWorld.effectBonesResult = ["Weapon": hand]
        host.fakeInventory.itemActions.dropHeldWeaponResult = Fixture.sword
    }

    @Test func theTargetIsReadFromTheFight() throws {
        loop.actionFactsResult = ActorActionFacts(attackState: .swing, isStaggered: true)
        let target = try #require(adapter.target(Self.foe))
        #expect(target.holdsLooseWeapon)
        #expect(target.isAttacking)
        #expect(target.isStaggered)
        #expect(!target.isWeaponDrawn)
        #expect(!target.isDead)
        #expect(!target.isEssential)
        #expect(!target.isInvulnerable)
    }

    @Test func theFlagsOfTheActorProtectIt() throws {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorFlagsResult = [.essential, .invulnerable]
        host.fakeScripts.bridge = bridge
        host.fakeCombat.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: .zero, isDead: true
        )
        let target = try #require(adapter.target(Self.foe))
        #expect(target.isEssential)
        #expect(target.isInvulnerable)
        #expect(target.isDead)
    }

    @Test func bareHandsAndAnUnloadedActorHaveNothingToDrop() {
        host.fakeInventory.itemConditions.conditionEquipmentResult = ActorEquipmentFacts()
        #expect(adapter.target(Self.foe)?.holdsLooseWeapon == false)
        host.fakeActorWorld.actorValueHolderResult = nil
        #expect(adapter.target(Self.foe) == nil)
    }

    @Test func theWeaponFallsFromTheHand() {
        #expect(adapter.dropWeapon(of: Self.foe))
        let drop = host.fakeInventory.itemActions.dropHeldWeaponCalls.first
        #expect(drop?.holder.key == Self.foe)
        #expect(drop?.placement.position == SIMD3(10, 20, 30))
        #expect(drop?.placement.location == .interior(FormID(1)))
        #expect(loop.noteDisarmCalls == [Self.foe])
    }

    @Test func withoutAHandNodeNothingFalls() {
        host.fakeEffectsWorld.effectBonesResult = [:]
        #expect(!adapter.dropWeapon(of: Self.foe))
        #expect(host.fakeInventory.itemActions.dropHeldWeaponCalls.isEmpty)
        #expect(loop.noteDisarmCalls.isEmpty)
    }
}
