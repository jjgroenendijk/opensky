// Theft at the choke points: a take from the world through `WorldItemRuntime`
// and from a container through `ContainerSession`. Both use `CrimeReporter`.
// The M12 chain supplies an NPC-owned sword and an unowned chest. Fixtures
// are synthetic.

import Foundation
@testable import OpenSkyCrime
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CrimeTheftHookTests {
    private typealias Chain = InventoryAcceptanceChain

    private let hold = CrimeFixture.key(CrimeFixture.Factions.hold)

    /// The session facts a crime needs, answered from the chain: the owner is
    /// whatever the reference or its cell claims, the place answers to the
    /// hold, and an item is worth what the fixture says.
    private final class FakeCrimeWorld: CrimeWorld {
        func storyActor(of _: ReferenceOwner) -> ReferenceKey? {
            nil
        }

        func storyActor(sharingBaseOf _: ReferenceKey) -> ReferenceKey? {
            nil
        }

        var owners: [ReferenceKey: ReferenceOwner] = [:]
        var faction: ReferenceKey? = CrimeFixture.key(CrimeFixture.Factions.hold)
        var values: [FormID: Int64] = [:]
        var actor = CrimeActor.player

        func crimeOwner(of key: ReferenceKey) -> ReferenceOwner? {
            owners[key]
        }

        func crimeOwner(of _: ItemOwner) -> ReferenceOwner? {
            nil
        }

        func ownOwner(of _: ReferenceKey) -> ItemOwner? {
            nil
        }

        func crimeFaction(in cell: CellSceneLocation?) -> ReferenceKey? {
            faction
        }

        func crimeCell(of key: ReferenceKey) -> CellSceneLocation? {
            InventoryAcceptanceChain.cell
        }

        func crimeItemValue(of item: FormID) -> Int64 {
            values[item] ?? 0
        }

        func crimeActor(_ key: ReferenceKey) -> CrimeActor {
            actor
        }

        func letsPickpocketGo(_: ReferenceKey) -> Bool {
            false
        }

        /// The owner, who belongs to the hold as every witness here does.
        func theftVictim(
            of _: CrimeEvent, owner: ReferenceOwner, ownersCount _: Bool
        ) -> CrimeParty? {
            CrimeParty(key: owner.key, crimeFaction: faction)
        }

        func crimeParty(_ actor: ReferenceKey, for _: CrimeKind) -> CrimeParty {
            CrimeParty(key: actor, crimeFaction: faction)
        }
    }

    /// The chain with a crime reporter attached, a live witness, and the loose
    /// sword marked as somebody else's property.
    @MainActor
    private struct Harness {
        let chain: Chain
        let world: FakeCrimeWorld
        let reporter: CrimeReporter

        init(witnessed: Bool = true, owned: Bool = true) throws {
            let store = WorldStateStore()
            world = FakeCrimeWorld()
            world.values[InventoryBaselineFixture.sword] = 25
            if owned {
                world.owners[Chain.key(Chain.looseSwordReference)] =
                    .actor(CrimeFixture.key(CrimeFixture.Actors.shopkeeper))
                world.owners[Chain.key(Chain.chestReference)] =
                    .actor(CrimeFixture.key(CrimeFixture.Actors.shopkeeper))
            }
            reporter = try CrimeReporter(
                runtime: CrimeRuntime(
                    store: store, factions: CrimeFixture.factionStore()
                ),
                world: world
            )
            if witnessed {
                reporter.witnesses = FixedCrimeWitnesses(
                    watching: .player, by: [CrimeFixture.key(CrimeFixture.Actors.resident)]
                )
            }
            chain = try Chain(store: store, crime: reporter)
        }
    }

    // MARK: - Taking from the world

    /// The acceptance shape in miniature: a witnessed take of an owned item
    /// marks the stack stolen and accrues half its value.
    @Test func aWitnessedTakeOfAnOwnedItemIsStolenAndCostsHalfItsValue() throws {
        let harness = try Harness()

        let outcome = try harness.chain.runtime.take(
            Chain.take(Chain.looseSwordReference, base: InventoryBaselineFixture.sword)
        )

        #expect(outcome.stolen)
        #expect(outcome.bounty == 12) // 25 gold, halved and rounded down.
        #expect(harness.reporter.runtime.crimeGold(of: hold) == 12)
        #expect(harness.reporter.runtime.crimeCounts(of: hold).theft == 1)
        #expect(
            harness.chain.runtime.inventory
                .stolenCount(of: InventoryBaselineFixture.sword, in: harness.chain.player) == 1
        )
    }

    /// The same take unwitnessed still marks the stack — "even if you were able
    /// to steal the item without being detected"
    /// (<https://en.uesp.net/wiki/Skyrim:Crime>) — and accrues nothing.
    @Test func anUnwitnessedTakeMarksTheStackAndAccruesNothing() throws {
        let harness = try Harness(witnessed: false)

        let outcome = try harness.chain.runtime.take(
            Chain.take(Chain.looseSwordReference, base: InventoryBaselineFixture.sword)
        )

        #expect(outcome.stolen)
        #expect(outcome.bounty == 0)
        #expect(harness.reporter.runtime.crimeGold(of: hold) == 0)
        #expect(harness.reporter.runtime.crimeCounts(of: hold).theft == 1)
        #expect(
            harness.chain.runtime.inventory
                .stolenCount(of: InventoryBaselineFixture.sword, in: harness.chain.player) == 1
        )
    }

    /// An unowned item is nobody's: no bounty, no marker, no ledger row.
    @Test func takingAnUnownedItemIsNoCrime() throws {
        let harness = try Harness(owned: false)

        let outcome = try harness.chain.runtime.take(
            Chain.take(Chain.looseSwordReference, base: InventoryBaselineFixture.sword)
        )

        #expect(!outcome.stolen)
        #expect(outcome.bounty == 0)
        #expect(harness.reporter.runtime.ledger().isEmpty)
        #expect(
            harness.chain.runtime.inventory
                .stolenCount(of: InventoryBaselineFixture.sword, in: harness.chain.player) == 0
        )
    }

    /// Property this actor may use is not theft, even though it plainly has an
    /// owner — the same rule a faction-owned chest and a shopkeeper's own
    /// counter both follow.
    /// The book bar asks before the take, so its Steal label matches the take.
    @Test func theTheftQuestionMatchesTheTake() throws {
        let take = Chain.take(Chain.looseSwordReference, base: InventoryBaselineFixture.sword)
        let owned = try Harness()
        let unowned = try Harness(owned: false)
        #expect(owned.chain.runtime.isTheft(take))
        #expect(!unowned.chain.runtime.isTheft(take))
    }

    @Test func takingPropertyTheActorMayUseIsNoCrime() throws {
        let harness = try Harness()
        harness.world.actor = CrimeActor(base: CrimeFixture.key(CrimeFixture.Actors.shopkeeper))

        let outcome = try harness.chain.runtime.take(
            Chain.take(Chain.looseSwordReference, base: InventoryBaselineFixture.sword)
        )

        #expect(!outcome.stolen)
        #expect(harness.reporter.runtime.ledger().isEmpty)
    }

    /// A session with no crime runtime takes exactly as it did before crime
    /// existed: everything is honest goods.
    @Test func aSessionWithNoCrimeRuntimeTakesHonestly() throws {
        let chain = try Chain()

        let outcome = try chain.runtime.take(
            Chain.take(Chain.looseSwordReference, base: InventoryBaselineFixture.sword)
        )

        #expect(!outcome.stolen)
        #expect(outcome.bounty == 0)
    }

    // MARK: - Taking from a container

    /// Opening an owned container is not a crime; taking out of it is, and the
    /// goods arrive marked.
    @Test func takingFromAnOwnedContainerIsTheftAndMarksWhatMoves() throws {
        let harness = try Harness()
        let session = try ContainerSession.open(
            Chain.search(Chain.chestReference, base: InventoryBaselineFixture.chest),
            in: harness.chain.runtime
        )
        #expect(session.ownership.isTheft)
        #expect(harness.reporter.runtime.ledger().isEmpty)

        try session.take(InventoryBaselineFixture.lockpick, count: 2)
        #expect(harness.reporter.runtime.ledger().isEmpty, "reported when the menu closes")
        let bounty = session.reportTheft()

        #expect(bounty == 1) // A lockpick is worth nothing here, and a theft costs at least 1.
        #expect(harness.reporter.runtime.crimeCounts(of: hold).theft == 1)
        #expect(
            harness.chain.runtime.inventory
                .stolenCount(of: InventoryBaselineFixture.lockpick, in: harness.chain.player)
                == 2
        )
    }

    /// "Taking your own items out of an owned container ... are not considered
    /// stealing" (same page): an unowned container hands over honest goods.
    @Test func takingFromAnUnownedContainerIsNoCrime() throws {
        let harness = try Harness(owned: false)
        let session = try ContainerSession.open(
            Chain.search(Chain.chestReference, base: InventoryBaselineFixture.chest),
            in: harness.chain.runtime
        )

        #expect(!session.ownership.isTheft)
        try session.take(InventoryBaselineFixture.lockpick, count: 1)

        #expect(harness.reporter.runtime.ledger().isEmpty)
        #expect(
            harness.chain.runtime.inventory
                .stolenCount(of: InventoryBaselineFixture.lockpick, in: harness.chain.player)
                == 0
        )
    }
}
