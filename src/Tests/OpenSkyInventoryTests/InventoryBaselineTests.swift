// InventoryBaselineResolver tests: what each owner kind holds before runtime
// changes, and how leveled entries expand. Fixtures come from
// InventoryBaselineFixture through `InventoryBaselineResolver.build(from:)`,
// so the record indexing is covered too.

import Foundation
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
import Testing

struct InventoryBaselineTests {
    private typealias Fixture = InventoryBaselineFixture

    // MARK: - Containers

    /// The chest holds three lockpicks, one gold, and one entry that is a
    /// leveled list. At player level 5 only the highest reachable level stays,
    /// so the iron cuirass at level 5 beats the sword at level 1.
    @Test func containerBaselineIsItsCNTOListWithLeveledEntriesExpanded() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .container(base: Fixture.chest))
        #expect(baseline.stacks.map(\.item) == [Fixture.gold, Fixture.lockpick, Fixture.cuirass])
        #expect(baseline.count(of: Fixture.lockpick) == 3)
        #expect(baseline.count(of: Fixture.gold) == 1)
        #expect(baseline.count(of: Fixture.cuirass) == 1)
        #expect(baseline.count(of: Fixture.sword) == 0)
        // A container wears nothing.
        #expect(baseline.equipped.isEmpty)
    }

    /// A reset with a quest item inside swaps only what the leveled list gave: the level 5
    /// cuirass becomes the level 1 sword, and the taken gold does not come back.
    @Test func aRerollKeepsEverythingThatIsNotLeveled() throws {
        let resolver = try Fixture.resolver(playerLevel: 1)
        let holder = InventoryHolder(
            key: .plugin(name: "test.esm", objectID: 0x50), owner: .container(base: Fixture.chest)
        )
        let held = ReferenceInventoryState(stacks: [
            InventoryStack(item: Fixture.lockpick, count: 3),
            InventoryStack(item: Fixture.cuirass, count: 1),
            InventoryStack(item: Fixture.helmet, count: 1)
        ])
        let after = resolver.rerolled(held, of: holder, frozen: FrozenLeveledRoll(playerLevel: 5))
        #expect(after.count(of: Fixture.lockpick) == 3)
        #expect(after.count(of: Fixture.helmet) == 1)
        #expect(after.count(of: Fixture.gold) == 0)
        #expect(after.count(of: Fixture.cuirass) == 0)
        #expect(after.count(of: Fixture.sword) == 1)
    }

    /// A placed chest keeps what its lists gave when a script adds an entry to one of them.
    /// A reset has no frozen roll, so the new entry counts.
    @Test func aFrozenChestKeepsItsPicksAfterAScriptEdit() throws {
        let resolver = try Fixture.resolver()
        let holder = InventoryHolder(
            key: .plugin(name: "test.esm", objectID: 0x50), owner: .container(base: Fixture.chest)
        )
        let frozen = try #require(resolver.frozenRoll(of: holder, playerLevel: 5))
        let before = resolver.baseline(of: holder, frozen: frozen)
        #expect(before.count(of: Fixture.cuirass) == 1)
        resolver.leveling.scriptEdits.setAddedEntries([Fixture.singlePickList: [
            LeveledList.Entry(addedForm: Fixture.helmet, level: 6, count: 1)
        ]])
        resolver.leveling.playerLevel.set(6)
        #expect(resolver.baseline(of: holder, frozen: frozen) == before)
        #expect(resolver.baselineCopies(of: holder, frozen: frozen).isEmpty)
        #expect(resolver.baseline(of: holder, frozen: nil).count(of: Fixture.helmet) == 1)
    }

    /// Only an owner whose records name a leveled list freezes a roll.
    @Test func onlyALeveledOwnerFreezesARoll() throws {
        let resolver = try Fixture.resolver()
        let key = ReferenceKey.plugin(name: "test.esm", objectID: 0x51)
        func frozen(_ owner: InventoryOwner) -> FrozenLeveledRoll? {
            resolver.frozenRoll(of: InventoryHolder(key: key, owner: owner), playerLevel: 5)
        }
        #expect(frozen(.actor(base: Fixture.lootedActor))?.picks.isEmpty == false)
        #expect(frozen(.actor(base: Fixture.outfitlessActor)) == nil)
        #expect(frozen(.container(base: Fixture.emptyChest)) == nil)
        #expect(frozen(.generated) == nil)
    }

    /// A `useAll` list is a bundle rather than a choice, and the CNTO count
    /// multiplies through every entry's own count.
    @Test func useAllListsContributeEveryEntryScaledByBothCounts() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .container(base: Fixture.leveledChest))
        // CNTO count 2 over a bundle of (cuirass x1, helmet x2).
        #expect(baseline.count(of: Fixture.cuirass) == 2)
        #expect(baseline.count(of: Fixture.helmet) == 4)
    }

    @Test func aMalformedOutfitIsCountedAsSkipped() throws {
        let broken = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup(
                "OTFT", contents: ESMFixture.malformedRecord("OTFT", formID: 0xBAD)
            )
        )
        #expect(InventoryBaselineResolver.build(from: broken).skippedRecords.count(of: "OTFT") == 1)
        #expect(try Fixture.resolver().skippedRecords.isEmpty)
    }

    /// An actor carries its `CNTO` items, leveled entries rolled at its level. Only a
    /// teammate wears carried armour, so the carried cuirass stays in the pack.
    @Test func anActorDoesNotWearCarriedArmour() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .actor(base: Fixture.lootedActor))
        #expect(baseline.count(of: Fixture.gold) == 5)
        #expect(baseline.count(of: Fixture.cuirass) == 1)
        #expect(baseline.equipped.isEmpty)
    }

    /// The outfit stays worn and the NPC holds the carried weapon with the higher
    /// damage, as the game picks the best weapon it carries.
    @Test func anActorHoldsItsBestCarriedWeapon() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .actor(base: Fixture.armedActor))
        #expect(baseline.equipped.contains(Fixture.greatsword))
        #expect(!baseline.equipped.contains(Fixture.sword))
        #expect(baseline.equipped.contains(Fixture.cuirass))
    }

    /// The death item rolls at the actor's own level, not the player's.
    @Test func theDeathItemRollsAtTheActorsLevel() throws {
        let resolver = try Fixture.resolver()
        resolver.leveling.playerLevel.set(50)
        let roll = resolver.leveling.roll(forActor: Fixture.lootedActor)
        let low = resolver.deathItemStacks(for: Fixture.lootedActor, roll: roll, level: 1)
        #expect(low == [OwnedStack(InventoryStack(item: Fixture.sword, count: 1))])
        let high = resolver.deathItemStacks(for: Fixture.lootedActor, roll: roll, level: 5)
        #expect(high == [OwnedStack(InventoryStack(item: Fixture.cuirass, count: 1))])
        #expect(resolver.deathItemStacks(for: Fixture.guardActor, roll: roll, level: 5).isEmpty)
    }

    @Test func emptyAndUnknownContainersBaselineEmpty() throws {
        let resolver = try Fixture.resolver()
        #expect(resolver.baseline(for: .container(base: Fixture.emptyChest)).isEmpty)
        #expect(resolver.baseline(for: .container(base: FormID(0xDEAD))).isEmpty)
    }

    // MARK: - Actors

    /// The outfit is both carried and worn; a carried-but-unworn outfit would
    /// start every NPC naked.
    @Test func actorBaselineIsItsResolvedDefaultOutfit() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .actor(base: Fixture.guardActor))
        // Outfit is the cuirass plus a useAll bundle of cuirass + 2 helmets,
        // so the cuirass reached twice stacks rather than appearing twice.
        #expect(baseline.count(of: Fixture.cuirass) == 2)
        #expect(baseline.count(of: Fixture.helmet) == 2)
        #expect(baseline.stacks.count == 2)
        #expect(baseline.equipped == [Fixture.cuirass, Fixture.helmet])
    }

    /// The sleep outfit's items are carried, and none of them is worn.
    @Test func theSleepOutfitIsCarriedNotWorn() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .actor(base: Fixture.sleeperActor))
        #expect(baseline.count(of: Fixture.cuirass) == 2)
        #expect(baseline.count(of: Fixture.helmet) == 2)
        #expect(baseline.equipped.isEmpty)
    }

    /// `useInventory` on a record with a template delegates the outfit upward,
    /// so the child's own DOFT is ignored and the parent's outfit is used.
    @Test func templatedActorInheritsItsParentsOutfit() throws {
        let resolver = try Fixture.resolver()
        let child = resolver.baseline(for: .actor(base: Fixture.templatedActor))
        let parent = resolver.baseline(for: .actor(base: Fixture.guardActor))
        #expect(child == parent)
        #expect(child.isEmpty == false)
    }

    @Test func actorWithNoOutfitOrABrokenChainBaselinesEmpty() throws {
        let resolver = try Fixture.resolver()
        #expect(resolver.baseline(for: .actor(base: Fixture.outfitlessActor)).isEmpty)
        #expect(resolver.baseline(for: .actor(base: FormID(0xDEAD))).isEmpty)
    }

    // MARK: - Player and generated owners

    /// The fixture has no `Player` record, so the player has no outfit to wear.
    @Test func playerAndGeneratedOwnersBaselineEmpty() throws {
        let resolver = try Fixture.resolver()
        #expect(resolver.baseline(for: .player) == .empty)
        #expect(resolver.baseline(for: .generated) == .empty)
    }

    /// The player wears the `Player` record's outfit, so the inventory holds
    /// and equips what the body is drawn wearing.
    @Test func playerBaselineIsThePlayerRecordsOutfit() throws {
        let resolver = try InventoryBaselineResolver.build(
            from: ESMFile(data: Fixture.pluginBytes(playerOutfit: Fixture.guardOutfit))
        )
        let player = resolver.baseline(for: .player)
        let guardBaseline = resolver.baseline(for: .actor(base: Fixture.guardActor))
        #expect(!player.isEmpty)
        #expect(player == guardBaseline)
        #expect(player.equipped == player.stacks.map(\.item))
    }

    // MARK: - Leveled expansion edge cases

    /// A list that points at itself must not recurse forever. The visited set
    /// stops it, and the form is kept as a plain stack rather than vanishing,
    /// which is the same fallback an unresolvable form gets.
    @Test func selfReferringListStopsAtTheCycleGuard() throws {
        let resolver = try Fixture.resolver()
        let baseline = resolver.baseline(for: .container(base: Fixture.chest))
        // Sanity: the fixture's other lists resolved, so this is not a
        // whole-resolver failure.
        #expect(baseline.isEmpty == false)

        let cyclic = InventoryBaselineFixture.cyclicList
        let expanded = expand(cyclic, using: resolver)
        #expect(expanded.count(of: cyclic) == 1)
    }

    /// A list with no entries contributes nothing rather than contributing
    /// itself, because the list did resolve — it simply resolved to nothing.
    @Test func emptyListContributesNothing() throws {
        let resolver = try Fixture.resolver()
        #expect(expand(Fixture.emptyList, using: resolver).isEmpty)
    }

    /// A form no index describes stays in the inventory as a plain stack: it
    /// really is in the container, it simply carries no weight or value here.
    @Test func unresolvableFormIsKeptAsAPlainStack() throws {
        let resolver = try Fixture.resolver()
        let unknown = FormID(0x00BA_DBAD)
        let expanded = expand(unknown, using: resolver)
        #expect(expanded.count(of: unknown) == 1)
        #expect(resolver.items.definition(unknown) == nil)
    }

    /// Expansion is only reachable through an owner, so a one-entry container
    /// is the probe: whatever `id` expands to is what comes out.
    private func expand(
        _ id: FormID,
        using resolver: InventoryBaselineResolver
    ) -> ReferenceInventoryState {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Probe"))
        fields += ESMFixture.field(
            "CNTO", InventoryFixture.cntoData(item: id.rawValue, count: 1)
        )
        var contents = ESMFixture.tes4()
        contents += ESMFixture.topGroup(
            "CONT", contents: ESMFixture.record("CONT", formID: 0x9000, data: fields)
        )
        guard let file = try? ESMFile(data: contents) else { return .empty }
        // The probe plugin supplies the container; the fixture resolver
        // supplies the leveled lists and item definitions being probed.
        let probe = InventoryBaselineResolver(
            items: ItemDefinitionStore(file: file),
            leveledItems: resolver.leveledItems,
            outfits: resolver.outfits,
            actors: resolver.actors
        )
        return probe.baseline(for: .container(base: FormID(0x9000)))
    }
}
