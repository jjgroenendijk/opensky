// The mark an outfit puts on its copies: which copies a new outfit destroys, when the whole
// outfit comes again, and what the gear routine puts on.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct OutfitMarkTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Scene = GearRoutineTests.Scene

    private static func inventory(
        _ scene: Scene
    ) throws -> (runtime: InventoryRuntime, holder: InventoryHolder) {
        try (
            #require(scene.harness.coordinator.equipment?.inventory),
            #require(scene.items.scriptHolder(scene.actor))
        )
    }

    /// The plugin's guard has two marked cuirasses. Its own copy does not count as a piece.
    @Test func anOwnCopyDoesNotStandForTheOutfit() throws {
        let scene = try GearRoutineTests.scene()
        let (inventory, holder) = try Self.inventory(scene)
        #expect(inventory.outfitPieces(Fixture.guardOutfit, of: holder)
            == [Fixture.cuirass: 2, Fixture.helmet: 2])
        #expect(scene.items.scriptAddItem(Fixture.cuirass, count: 1, to: scene.actor))
        inventory.destroyOutfit(Fixture.guardOutfit, of: holder)
        #expect(inventory.outfitPieces(Fixture.guardOutfit, of: holder).isEmpty)
        #expect(inventory.count(of: Fixture.cuirass, in: holder) == 1)

        #expect(scene.items.scriptDressAfterAdd(on: scene.actor).value)
        #expect(inventory.outfitPieces(Fixture.guardOutfit, of: holder)
            == [Fixture.cuirass: 2, Fixture.helmet: 2])
        #expect(inventory.count(of: Fixture.cuirass, in: holder) == 3)
    }

    @Test func aNewOutfitLeavesTheActorsOwnCopy() throws {
        let scene = try GearRoutineTests.scene()
        #expect(scene.items.scriptAddItem(Fixture.cuirass, count: 1, to: scene.actor))
        #expect(scene.items.scriptSetOutfit(Fixture.emptyOutfit, on: scene.actor).value)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 1)
        #expect(scene.items.scriptItemCount(Fixture.helmet, in: scene.actor) == 0)
        #expect(scene.worn == [Fixture.greatsword])
    }

    /// A piece the player took is no longer the actor's to lose.
    @Test func aTakenPieceStaysWithThePlayer() throws {
        let scene = try GearRoutineTests.scene()
        #expect(scene.items.scriptRemoveItem(
            Fixture.helmet, count: 1, from: scene.actor, to: .player
        ).value)
        #expect(scene.items.scriptSetOutfit(Fixture.emptyOutfit, on: scene.actor).value)
        #expect(scene.items.scriptItemCount(Fixture.helmet, in: .player) == 1)
        #expect(scene.items.scriptItemCount(Fixture.helmet, in: scene.actor) == 0)
    }

    /// The sleep outfit goes on at once, and the next gear choice drops it.
    @Test func theSleepOutfitLastsUntilTheNextGearChoice() throws {
        let scene = try GearRoutineTests.scene(base: Fixture.outfitlessActor)
        #expect(scene.items.scriptSetSleepOutfit(Fixture.guardOutfit, on: scene.actor).value)
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet])
        #expect(scene.items.scriptDressAfterAdd(on: scene.actor).value)
        #expect(scene.worn.isEmpty)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 2)
    }

    /// The base's own sleep outfit gives way to a new one.
    @Test func aNewSleepOutfitDestroysTheOldOne() throws {
        let scene = try GearRoutineTests.scene(base: Fixture.sleeperActor)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 2)
        #expect(scene.items.scriptSetSleepOutfit(Fixture.emptyOutfit, on: scene.actor).value)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 0)
        #expect(scene.worn.isEmpty)
    }

    @Test func aDisabledActorGetsTheOutfitAndDoesNotPutItOn() throws {
        let scene = try GearRoutineTests.scene(base: Fixture.outfitlessActor)
        let (inventory, _) = try Self.inventory(scene)
        inventory.store.set(ReferenceEnableState.disabled, for: scene.actor)
        #expect(scene.items.scriptSetOutfit(Fixture.guardOutfit, on: scene.actor).value)
        #expect(scene.items.scriptItemCount(Fixture.cuirass, in: scene.actor) == 2)
        #expect(scene.worn.isEmpty)
    }

    /// A script that takes a worn item by its reference makes the actor dress again.
    @Test func aReferenceTakenFromAnActorRunsTheRoutine() throws {
        let scene = try GearRoutineTests.scene()
        let (inventory, holder) = try Self.inventory(scene)
        let reference = ReferenceKey.generated(0x51)
        #expect(inventory.editCopy(
            of: Fixture.greatsword, in: holder, where: { _ in true },
            { $0.reference = ItemReference(key: reference, count: 1) }
        ))
        let moved = scene.items.scriptRemove(
            .reference(reference), count: 1, from: scene.actor, to: nil
        )
        #expect(moved.value == [InventoryStack(item: Fixture.greatsword, count: 1)])
        #expect(moved.commands == [.equipmentChanged(holder)])
        #expect(scene.worn == [Fixture.cuirass, Fixture.helmet, Fixture.sword])
    }

    /// A form list from the player to a follower names both, because both changed.
    @Test func aListForATeammateReportsBothHolders() throws {
        let scene = try GearRoutineTests.scene(isTeammate: true)
        let (_, holder) = try Self.inventory(scene)
        #expect(scene.items.scriptAddItem(Fixture.gauntlets, count: 1, to: .player))
        let moved = scene.items.scriptRemove(
            .list([Fixture.gauntlets]), count: 1, from: .player, to: scene.actor
        )
        #expect(moved.commands == [.equipmentChanged(.player), .equipmentChanged(holder)])
        #expect(scene.worn.contains(Fixture.gauntlets))
    }

    /// Two copies that differ only in who made them share one menu row.
    @Test func theMarkSplitsNoMenuRow() {
        var made = ItemCopy()
        made.outfit = Fixture.guardOutfit
        #expect(made.kind.isPlain)
        #expect(!made.isPlain)
    }
}
