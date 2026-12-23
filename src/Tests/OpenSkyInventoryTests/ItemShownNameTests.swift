// The name one copy of an item shows, and what a theft tells the story manager
// (docs/skyrim/ui/journal.md#display-names).

import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
import OpenSkyWorldState
import Testing

@MainActor
struct ItemShownNameTests {
    private typealias Fixture = InventoryBaselineFixture
    private static let quest = FormID(0x900)

    private static func copy(level: Int32 = 0, typed: String? = nil, quest: FormID?) -> ItemCopy {
        var copy = ItemCopy(level: level)
        copy.name = typed
        copy.questText = quest.map { ItemQuestText(message: nil, quest: $0, run: 1) }
        return copy
    }

    /// The quest's name hides a typed one, and a name whose message is gone hides nothing.
    @Test func aQuestNameComesBeforeATypedOne() throws {
        let harness = try InventoryCoordinatorTests.harness()
        let cards = harness.coordinator.itemCards
        let own = cards.shownName(of: Fixture.sword, copy: .plain)
        #expect(own == harness.coordinator.name(of: Fixture.sword))
        harness.world.questNames[Self.quest] = "Stolen"
        #expect(cards.shownName(
            of: Fixture.sword, copy: Self.copy(typed: "Biter", quest: Self.quest)
        ) == "Stolen \(own)")
        #expect(cards.shownName(
            of: Fixture.sword, copy: Self.copy(typed: "Biter", quest: FormID(0x901))
        ) == "Biter")
    }

    @Test func aTemperedCopyAddsItsQualityWord() throws {
        let harness = try InventoryCoordinatorTests.harness()
        harness.world.questNames[Self.quest] = "Stolen"
        let cards = harness.coordinator.itemCards
        let own = harness.coordinator.name(of: Fixture.sword)
        #expect(cards.shownName(of: Fixture.sword, copy: Self.copy(level: 1, quest: nil))
            == "\(own) (Fine)")
        #expect(cards.shownName(of: Fixture.sword, copy: Self.copy(level: 1, quest: Self.quest))
            == "Stolen \(own) (Fine)")
    }

    /// A stolen item names the actor that owns it; an item nobody owns names nobody.
    @Test(arguments: [true, false])
    func aTakenItemTellsWhoOwnedIt(stolen: Bool) throws {
        let events = StoryEventRecorder()
        let owner = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x3000)
        let shopkeeper = ReferenceKey.generated(9)
        let crime = FakeCopyCrime(owners: [:])
        crime.placeOwner = stolen ? .actor(owner) : nil
        crime.storyActors = [owner: shopkeeper]
        let items = try WorldItemRuntimeTests.standardHarness()
        let world = InventoryCoordinatorTests.FakeWorld()
        world.crosshairInteraction = InventoryCoordinatorTests.looseItem
        let coordinator = InventoryCoordinator(
            world: world, lockWorld: FakeLockWorld(),
            data: InventorySessionData(items: WorldItemRuntime(
                inventory: items.runtime.inventory, references: items.references, crime: crime
            )),
            seams: InventorySeams(storyEvents: events)
        )
        coordinator.itemActions.takeInteractionTarget()
        #expect(events.events.count == 1)
        #expect(events.events.first?.actor1 == (stolen ? shopkeeper : nil))
    }
}
