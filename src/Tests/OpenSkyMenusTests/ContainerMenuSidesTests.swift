// Both owners' tabs around the divider, and the text of the barter movie's raw deal question.

@testable import OpenSkyFormatsSWF
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct ContainerMenuSidesTests {
    private var model: ContainerMenuModel {
        let pane = InventoryMenuModel(
            allEntries: [], categories: InventoryMenuCategory.engineOrder,
            carriedWeight: 0, gold: 0
        )
        return ContainerMenuModel(
            mode: .barter, container: pane, player: pane, pricing: .vanilla,
            containerName: "Merchant"
        )
    }

    @Test func theDividerSeparatesTheTwoOwnersTabs() {
        var model = model
        let count = model.container.categoryLabels.count
        let rows = ContainerMenuMovieBridge.categoryRows(model)
        #expect(rows.count == count * 2 + 1)
        #expect(rows.firstIndex { $0["flag"] == .integer(0) } == count)
        #expect(model.selectedTab < count)
        model.switchSide()
        #expect(model.selectedTab > count)
    }

    @Test func theRawDealTextNamesTheValueAndTheMerchantsGold() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let menu = SWFDisplayObject(content: .clip(nil))
        menu.name = "Menu_mc"
        runtime.root.addChild(menu, atDepth: 1)
        menu.object.assign(.integer(30), for: ContainerMenuMovieBridge.vendorGoldName)
        var texts = TradeTexts.vanilla
        texts.merchantShort = "Value %d, vendor %d."

        let text = ContainerMenuMovieBridge.rawDealText(
            arguments: [.number(120)], texts: texts, runtime: runtime
        )

        #expect(text == "Value 120, vendor 30.")
    }

    private func menuClip(in runtime: SWFMovieRuntime) -> SWFDisplayObject {
        let menu = SWFDisplayObject(content: .clip(nil))
        menu.name = "Menu_mc"
        runtime.root.addChild(menu, atDepth: 1)
        return menu
    }

    @Test func selectingACategoryMarksTheActiveSidesTabOnTheMenu() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let menu = menuClip(in: runtime)
        var model = model
        model.switchSide()

        ContainerMenuMovieBridge.selectCategory(of: model, runtime: runtime)

        let selected = menu.object
            .lookup(ContainerMenuMovieBridge.selectedCategoryName)?.property.value
        #expect(selected == .integer(model.selectedTab))
    }

    @Test func offeringAnAmountAnswersTheQuantitySlider() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let menu = menuClip(in: runtime)
        let log = MenuMovieCallLog(
            runtime: runtime, names: [ContainerMenuMovieBridge.quantitySelectMethod], on: menu
        )

        ContainerMenuMovieBridge.offer(count: 7, runtime: runtime)

        let event = try #require(
            log.arguments(of: ContainerMenuMovieBridge.quantitySelectMethod)?.first?.objectValue
        )
        #expect(event.lookup("amount")?.property.value == .integer(7))
    }

    @Test func theBarterMovieGetsItsPriceMultipliers() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(
            runtime: runtime, names: [ContainerMenuMovieBridge.barterMultiplierCallback],
            on: menuClip(in: runtime)
        )
        ContainerMenuMovieBridge.publishMultipliers(model, runtime: runtime)
        let pricing = model.pricing
        #expect(log.arguments(of: ContainerMenuMovieBridge.barterMultiplierCallback) == [
            .number(pricing.basePriceFactor * pricing.buyModifier),
            .number(pricing.sellModifier / pricing.basePriceFactor)
        ])
    }
}
