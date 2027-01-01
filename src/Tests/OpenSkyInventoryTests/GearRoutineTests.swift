// When an NPC dresses again: a trade with a teammate, a lost worn item, a new outfit, and a
// bare actor whose cell loads.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct GearRoutineTests {
    private typealias Fixture = InventoryBaselineFixture

    /// One placed NPC in the guard outfit, with a sword and a greatsword of its own.
    @MainActor struct Scene {
        let harness: InventoryCoordinatorTests.Harness
        let actor: ReferenceKey

        var items: InventoryCoordinator.ScriptItems {
            harness.coordinator.scriptItems
        }

        var worn: Set<FormID> {
            let holder = items.scriptHolder(actor)
            return Set(holder.flatMap { harness.coordinator.equipment?.equipped(on: $0) } ?? [])
        }
    }

    static func scene(
        isTeammate: Bool = false, base actorBase: FormID = InventoryBaselineFixture.armedActor
    ) throws -> Scene {
        let harness = try InventoryCoordinatorTests.harness()
        let formID = FormID(0x0000_0BAD)
        var base = Data()
        base.appendUInt32(actorBase.rawValue)
        let placed = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: formID.rawValue,
            data: ESMFixture.field("NAME", base) + ESMFixture.field("DATA", Data(count: 24))
        )))
        let entry = RuntimeReferenceEntry(
            key: .plugin(name: "skyrim.esm", objectID: formID.objectID), formID: formID,
            isPersistent: true, record: .actor(placed)
        )
        harness.references.index = RuntimeReferenceIndex(entries: [entry])
        harness.world.teammates = isTeammate ? [entry.key] : []
        return Scene(harness: harness, actor: entry.key)
    }

    @Test func aScriptedMoveFromThePlayerDressesOnlyATeammate() throws {
        for isTeammate in [true, false] {
            let scene = try Self.scene(isTeammate: isTeammate)
            #expect(scene.items.scriptAddItem(Fixture.gauntlets, count: 1, to: .player))
            let moved = scene.items.scriptRemoveItem(
                Fixture.gauntlets, count: 1, from: .player, to: scene.actor
            )
            #expect(moved.value)
            #expect(moved.commands.count == (isTeammate ? 2 : 1))
            #expect(scene.worn.contains(Fixture.gauntlets) == isTeammate)
        }
    }

    @Test func anItemThatIsNoGearDressesNobody() throws {
        let scene = try Self.scene(isTeammate: true)
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)
        #expect(scene.items.scriptAddItem(Fixture.lockpick, count: 1, to: .player))
        #expect(scene.items.scriptRemoveItem(
            Fixture.lockpick, count: 1, from: .player, to: scene.actor
        ).value)
        #expect(scene.worn.isEmpty)
    }

    @Test func aLostWeaponIsReplacedByTheNextBest() throws {
        let scene = try Self.scene()
        #expect(scene.worn.contains(Fixture.greatsword))
        #expect(scene.items.scriptRemoveItem(
            Fixture.greatsword, count: 1, from: scene.actor, to: nil
        ).value)
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet, Fixture.sword])
    }

    /// One lost piece is not given again. With the last piece gone, the whole outfit is.
    @Test func theOutfitIsGivenAgainOnlyAsAWhole() throws {
        let scene = try Self.scene()
        func remove(_ item: FormID) -> Bool {
            scene.items.scriptRemoveItem(item, count: 9, from: scene.actor, to: nil).value
        }
        #expect(remove(Fixture.cuirass))
        #expect(scene.worn == [Fixture.helmet, Fixture.greatsword])
        #expect(remove(Fixture.helmet))
        #expect(scene.worn == [Fixture.greatsword], "it waits for the refresh of the model")
        #expect(scene.harness.coordinator.teammateTrades.dressWaitingActors().count == 1)
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet, Fixture.greatsword])
    }

    /// A locked piece of other armour keeps the outfit off.
    @Test func aLockedItemOverAnOutfitSlotKeepsTheOutfitOff() throws {
        let scene = try Self.scene()
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)
        #expect(scene.items.scriptEquipItem(
            Fixture.leatherCuirass, on: scene.actor, preventRemoval: true
        ).value)
        #expect(scene.items.scriptDressAfterAdd(on: scene.actor).value)
        #expect(scene.worn == [Fixture.leatherCuirass, Fixture.greatsword])
    }

    @Test func aScriptGiftDressesALivingNPCOnly() throws {
        let scene = try Self.scene()
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)
        #expect(!scene.items.scriptDressAfterAdd(on: .player).value)
        scene.harness.world.deadActors = [scene.actor]
        #expect(!scene.items.scriptDressAfterAdd(on: scene.actor).value)
        #expect(scene.worn.isEmpty)
        scene.harness.world.deadActors = []
        #expect(scene.items.scriptDressAfterAdd(on: scene.actor).commands.count == 1)
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet, Fixture.greatsword])
    }

    /// A pickpocket takes one sword: the NPC keeps its bare slots and draws the other sword,
    /// unless it fights.
    @Test func aStolenWeaponIsReplacedWithoutTheRoutine() throws {
        for isFighting in [false, true] {
            let scene = try Self.scene()
            let coordinator = scene.harness.coordinator
            let holder = try #require(scene.items.scriptHolder(scene.actor))
            let inventory = try #require(coordinator.runtime?.inventory)
            #expect(scene.items.scriptUnequipItem(Fixture.helmet, on: scene.actor).value)
            scene.harness.world.fighters = isFighting ? [scene.actor] : []
            let worn = inventory.inventory(of: holder).equipped
            try inventory.transfer(Fixture.greatsword, count: 1, from: holder, to: .player)
            coordinator.gearRoutine.itemsMoved(
                [Fixture.greatsword], from: holder, to: .player, wornBefore: worn
            )
            #expect(scene.worn == (isFighting
                    ? [Fixture.cuirass] : [Fixture.cuirass, Fixture.sword]))
        }
    }

    /// A lost piece makes no new copy of it, and a dead actor never dresses.
    @Test func aLostOutfitPieceAndADeadActorRunNothing() throws {
        let guardScene = try Self.scene()
        #expect(guardScene.items.scriptRemoveItem(
            Fixture.cuirass, count: 9, from: guardScene.actor, to: .player
        ).value)
        #expect(guardScene.items.scriptItemCount(Fixture.cuirass, in: guardScene.actor) == 0)

        let body = try Self.scene()
        body.harness.world.deadActors = [body.actor]
        #expect(body.items.scriptRemoveItem(
            Fixture.greatsword, count: 1, from: body.actor, to: .player
        ).value)
        #expect(!body.worn.contains(Fixture.sword))
    }

    /// A dismissed follower goes back to its outfit, and keeps the gift in its pack.
    @Test func aBareActorDressesWhenItsCellLoads() throws {
        let scene = try Self.scene()
        let trades = scene.harness.coordinator.teammateTrades
        #expect(scene.items.scriptAddItem(Fixture.gauntlets, count: 1, to: scene.actor))
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)

        scene.harness.world.deadActors = [scene.actor]
        trades.dressBareActors([scene.actor])
        #expect(scene.worn.isEmpty)

        scene.harness.world.deadActors = []
        trades.dressBareActors([scene.actor])
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet, Fixture.greatsword])
    }

    @Test func anActorThatIsBareInTheSaveStaysSoWhileItLoads() throws {
        let scene = try Self.scene()
        let trades = scene.harness.coordinator.teammateTrades
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)
        trades.saveLoadBegan()
        trades.dressBareActors([scene.actor])
        #expect(scene.worn.isEmpty)
        trades.saveLoadEnded()
        trades.dressBareActors([scene.actor])
        #expect(!scene.worn.isEmpty)
    }

    @Test func aPackageWithWeaponsUnequippedDressesTheActorWithoutOne() throws {
        let scene = try Self.scene()
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)
        scene.harness.world.unarmedActors = [scene.actor]
        scene.harness.coordinator.teammateTrades.dressBareActors([scene.actor])
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet])
    }

    @Test func anActorThatWearsSomethingKeepsItWhenItsCellLoads() throws {
        let scene = try Self.scene()
        #expect(scene.items.scriptUnequipAll(on: scene.actor).value)
        #expect(scene.items.scriptEquipItem(
            Fixture.helmet, on: scene.actor, preventRemoval: false
        ).value)
        scene.harness.coordinator.teammateTrades.dressBareActors([scene.actor])
        #expect(scene.worn == [Fixture.helmet])
    }

    /// An actor that is not loaded keeps waiting, and a dead one never dresses.
    @Test func aWaitingActorDressesOnceItIsLoadedAndAlive() throws {
        for isDead in [false, true] {
            let scene = try Self.scene()
            let trades = scene.harness.coordinator.teammateTrades
            #expect(scene.items.scriptRemoveItem(
                Fixture.cuirass, count: 10, from: scene.actor, to: nil
            ).value)
            let loaded = scene.harness.references.index
            scene.harness.references.index = RuntimeReferenceIndex(entries: [])
            #expect(trades.dressWaitingActors().isEmpty)
            scene.harness.references.index = loaded
            scene.harness.world.deadActors = isDead ? [scene.actor] : []
            #expect(trades.dressWaitingActors().count == (isDead ? 0 : 1))
            #expect(trades.dressWaitingActors().isEmpty)
        }
    }

    /// Every actor gets its first inventory back; only a teammate picks armour from it.
    @Test func aResetTeammatePicksItsArmour() throws {
        for isTeammate in [true, false] {
            let scene = try Self.scene(isTeammate: isTeammate)
            let trades = scene.harness.coordinator.teammateTrades
            trades.actorReset(scene.actor)
            #expect(trades.dressWaitingActors().count == (isTeammate ? 1 : 0))
        }
    }

    @Test func anActorPlacedDeadWearsItsOutfitAndHoldsNoWeapon() throws {
        let scene = try Self.scene()
        let holder = try #require(scene.items.scriptHolder(scene.actor))
        var inventory = try #require(scene.harness.coordinator.runtime?.inventory)
        #expect(inventory.baseline(of: holder).equipped.contains(Fixture.greatsword))
        inventory = InventoryRuntime(store: inventory.store, baselines: inventory.baselines)
        inventory.startsDead = { $0 == scene.actor }
        let body = inventory.baseline(of: holder)
        #expect(Set(body.equipped) == [Fixture.cuirass, Fixture.helmet])
        #expect(body.count(of: Fixture.greatsword) == 1)
    }

    /// The old outfit leaves, and the carried weapons are no part of it.
    @Test func aNewOutfitDressesTheActor() throws {
        let scene = try Self.scene()
        #expect(scene.items.scriptEquipItem(
            Fixture.gauntlets, on: scene.actor, preventRemoval: false
        ).value)
        #expect(scene.items.scriptSetOutfit(Fixture.emptyOutfit, on: scene.actor).value)
        #expect(scene.worn == [Fixture.greatsword])
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 0)
        #expect(scene.items.scriptItemCount(Fixture.sword, in: scene.actor) == 1)
    }

    /// The trade list hides the outfit only, so the carried weapons can be taken.
    @Test func theHiddenOutfitLeavesTheCarriedWeaponsOut() throws {
        let scene = try Self.scene(isTeammate: true)
        let holder = try #require(scene.items.scriptHolder(scene.actor))
        let hidden = scene.harness.coordinator.teammateTrades.teammateOutfit(of: holder)
        #expect(Set(hidden.keys) == [Fixture.cuirass, Fixture.helmet])
    }

    @Test func aGiftDressesATeammate() throws {
        let scene = try Self.scene(isTeammate: true)
        let holder = try #require(scene.items.scriptHolder(scene.actor))
        #expect(scene.items.scriptAddItem(Fixture.gauntlets, count: 1, to: scene.actor))
        #expect(!scene.worn.contains(Fixture.gauntlets))
        scene.harness.coordinator.teammateTrades.giftMoved(
            Fixture.gauntlets, with: holder, giving: true, wornBefore: []
        )
        #expect(scene.worn.contains(Fixture.gauntlets))
    }
}

extension InventoryCoordinatorTests.FakeWorld {
    func isPlayerTeammate(_ key: ReferenceKey) -> Bool {
        teammates.contains(key)
    }

    func isFighting(_ key: ReferenceKey) -> Bool {
        fighters.contains(key)
    }

    func hadBody(_ key: ReferenceKey) -> Bool {
        builtActors?.contains(key) ?? true
    }

    func isDead(_ key: ReferenceKey) -> Bool {
        deadActors.contains(key)
    }

    func leavesWeaponsOut(_ key: ReferenceKey) -> Bool {
        unarmedActors.contains(key)
    }
}

extension GearRoutineTests {
    /// A second bound weapon enchantment stays off for the menu, a script, and an NPC.
    @Test func aRefusedEnchantmentStaysOffHoweverItIsEquipped() throws {
        let scene = try Self.scene(isTeammate: true)
        let coordinator = scene.harness.coordinator
        scene.harness.world.refusedEnchantments = [InventoryBaselineFixture.gauntlets]
        let gloves = InventoryBaselineFixture.gauntlets
        #expect(!scene.items.scriptEquipItem(gloves, on: .player, preventRemoval: false).value)
        let used = coordinator.equipmentChanges.equipItem(gloves, on: .player)
        #expect(used.commands.isEmpty)
        #expect(coordinator.equipmentChanges.equippedReadout(on: .player).isEmpty)
        #expect(scene.items.scriptRemoveItem(
            gloves, count: 1, from: .player, to: scene.actor
        ).value)
        #expect(!scene.worn.contains(gloves))
    }
}
