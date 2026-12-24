// The container and barter movies own their category list: an arrow key goes to the movie,
// and the model takes the side, the category, or the row the movie then selects.

import OpenSkyFormatsESM
import OpenSkyFormatsSWF
@testable import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct ContainerMenuNavigationTests {
    private static func pane(_ categories: [InventoryMenuCategory]) -> InventoryMenuModel {
        let entries = (1 ... 3).map {
            InventoryMenuEntry(
                item: FormID(UInt32($0)), name: "\($0)", count: 1, weight: 0, value: 0,
                isEquipped: false, family: .weapon
            )
        }
        return InventoryMenuModel(
            allEntries: entries, categories: categories, carriedWeight: 0, gold: 0
        )
    }

    private static func tabs(whole: Bool) -> ContainerMenuTabs {
        ContainerMenuTabs(
            texts: .vanilla, containerName: "Chest", playerName: "Lydia",
            showsWholeContainerBlock: whole
        )
    }

    private static func model(whole: Bool = false) -> ContainerMenuModel {
        let tabs = tabs(whole: whole)
        return ContainerMenuModel(
            mode: .container, container: pane(tabs.container), player: pane(tabs.player),
            pricing: .vanilla, containerName: "Chest"
        )
    }

    @Test func eachBlockStartsWithItsOwnersNameAndOnlyAMerchantOrFollowerHasMore() {
        let plain = Self.tabs(whole: false), whole = Self.tabs(whole: true)
        #expect(plain.container.map(\.label) == ["Chest"])
        #expect(whole.container.count == InventoryMenuCategory.engineOrder.count)
        #expect(whole.container.first?.label == "Chest")
        #expect(plain.player == whole.player)
        #expect(plain.player.first?.label == "Lydia")
        #expect(plain.player[1].label == InventoryMenuCategory.engineOrder[1].label)
        #expect(plain.player.allSatisfy { !$0.favourites })
    }

    @Test func aTabPastTheDividerShowsThePlayersSide() {
        var model = Self.model()
        model.selectTab(3)
        #expect(model.side == .player)
        #expect(model.player.selectedCategoryIndex == 1)
        #expect(model.selectedTab == 3)
        model.selectTab(0)
        #expect(model.side == .container)
        #expect(model.selectedTab == 0)
    }

    @Test func theDividerAndAMissingTabChangeNothing() {
        var model = Self.model(whole: true)
        model.selectTab(2)
        let before = model
        model.selectTab(model.container.categories.count)
        model.selectTab(99)
        #expect(model == before)
    }

    @Test func aNewTabFromTheMovieSwitchesTheSideAndResetsTheRow() throws {
        let movie = try InventoryMenuNavigationTests.movie()
        var model = Self.model()
        model.select(2)
        movie.categories.object.assign(.integer(2), for: "iSelectedIndex")
        movie.items.object.assign(.integer(1), for: "iSelectedIndex")
        var sent: [MenuInputEvent] = []
        let moved = ContainerMenuMovieBridge
            .navigate(.down, model: &model, runtime: movie.runtime) {
                sent.append($0)
                return true
            }
        #expect(moved)
        #expect(sent == [.move(.down)])
        #expect(model.side == .player)
        #expect(model.active.selectedCategoryIndex == 0)
        #expect(model.active.selectedIndex == 0)
    }

    @Test func theSameTabTakesTheMoviesRow() throws {
        let movie = try InventoryMenuNavigationTests.movie()
        var model = Self.model()
        movie.categories.object.assign(.integer(0), for: "iSelectedIndex")
        movie.items.object.assign(.integer(2), for: "iSelectedIndex")
        let bridge = ContainerMenuMovieBridge.self
        let moved = bridge.navigate(.down, model: &model, runtime: movie.runtime) { _ in true }
        #expect(moved)
        #expect(model.side == .container)
        #expect(model.active.selectedIndex == 2)
        let declined = bridge.navigate(.left, model: &model, runtime: movie.runtime) { _ in false }
        #expect(!declined)
        #expect(model.active.selectedIndex == 2)
    }

    /// The cursor selects without a key, so the menu learns whether anything changed.
    @Test func theCursorsSelectionIsTakenOnce() throws {
        let movie = try InventoryMenuNavigationTests.movie()
        var model = Self.model()
        movie.categories.object.assign(.integer(0), for: "iSelectedIndex")
        movie.items.object.assign(.integer(2), for: "iSelectedIndex")
        let bridge = ContainerMenuMovieBridge.self
        #expect(bridge.adoptSelection(into: &model, runtime: movie.runtime))
        #expect(model.active.selectedIndex == 2)
        #expect(!bridge.adoptSelection(into: &model, runtime: movie.runtime))
        movie.categories.object.assign(.integer(2), for: "iSelectedIndex")
        #expect(bridge.adoptSelection(into: &model, runtime: movie.runtime))
        #expect(model.side == .player)
    }

    @Test func publishingLeavesTheFocusToTheMovieAndFadesTheCardInOnlyBesideTheRows() throws {
        let movie = try InventoryMenuNavigationTests.movie()
        let menu = try #require(movie.lists.parent)
        let holder = SWFDisplayObject(content: .clip(nil))
        holder.name = "ItemCardFadeHolder_mc"
        menu.addChild(holder, atDepth: 40)
        let card = SWFDisplayObject(content: .clip(nil))
        card.name = "ItemCard_mc"
        holder.addChild(card, atDepth: 1)
        let calls = MenuMovieCallLog(runtime: movie.runtime, names: ["FadeInCard"], on: card)
        movie.runtime.focus(movie.categories)

        movie.lists.object.assign(.integer(1), for: "iCurrentState")
        ContainerMenuMovieBridge.publish(Self.model(), runtime: movie.runtime)
        #expect(movie.runtime.focusTarget === movie.categories)
        #expect(calls.arguments(of: "FadeInCard") == nil)

        movie.lists.object.assign(.integer(2), for: "iCurrentState")
        ContainerMenuMovieBridge.publish(Self.model(), runtime: movie.runtime)
        #expect(movie.runtime.focusTarget === movie.categories)
        #expect(calls.arguments(of: "FadeInCard") != nil)
    }
}
