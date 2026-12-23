// The line under the crafting menu's card: what each entry prints, and its colour.

import OpenSkyInventoryInterface
import Testing

struct CraftingLineEntryTests {
    @Test func aComponentPrintsItsCountsOnlyWhenTheyMatter() {
        #expect(CraftingLineEntry(component: "Iron Ingot", needed: 5, owned: 2).text
            == "5 Iron Ingot (2)")
        #expect(CraftingLineEntry(component: "Leather", needed: 1, owned: 0).text == "Leather")
        #expect(!CraftingLineEntry(component: "Leather", needed: 1, owned: 0).isMet)
        #expect(CraftingLineEntry(component: "Leather", needed: 1, owned: 1).isMet)
    }

    @Test func aPlacePrintsTheChoiceOrTheGeneralWordWithoutCounts() {
        let empty = CraftingLineEntry(choice: nil, empty: "Soul Gem")
        #expect(empty.text == "Soul Gem")
        #expect(!empty.isMet)
        let filled = CraftingLineEntry(choice: "Iron Sword", empty: "Item")
        #expect(filled.text == "Iron Sword")
        #expect(filled.isMet)
    }

    @Test func theLineColoursEachEntryWithItsComma() {
        let line = CraftingLineEntry.html(title: "Requires", entries: [
            CraftingLineEntry(choice: "Salt & <Pepper>", empty: "Ingredient"),
            CraftingLineEntry(choice: nil, empty: "Optional")
        ])
        #expect(line == "Requires: <font color='#FFFFFF'>Salt &amp; &lt;Pepper&gt;, </font>"
            + "<font color='#777777'>Optional</font>")
    }
}
