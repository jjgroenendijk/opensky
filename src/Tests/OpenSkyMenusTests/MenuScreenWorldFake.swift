// One fake world behind every small menu screen, so each test sets only the answers
// its screen reads.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering

@MainActor
final class FakeMenuScreenWorld: MenuScreenWorld, MenuInputConsumer {
    var renderer: (any RendererPort)?

    var viewCamera: FreeFlyCamera? {
        nil
    }

    var uiScene = UIScene.empty
    var hudLines: [String] = []
    var actions: [String] = []

    var cards: [ReferenceKey: TrainingCard] = [:]
    var trainRefusal: String?
    var nearestTrainer: ReferenceKey?

    var books: [FormID: BookContent] = [:]
    var bookNotice: String?
    var tomes: Set<FormID> = []

    var giftMoves = true
    var giftAnswers: [UInt64: Int32] = [:]

    var topics: [String: HelpTopic] = [:]

    var categories: [ItemListCategory] = []

    var craftingStationName: String?
    var craftingDescription: String?
    var craftingSkill: CraftingSkillBar?
    var itemCards: [FormID: InventoryItemCard] = [:]

    var itemModels: [FormID: ItemPreviewModel] = [:]
    var displayObjectModels: [ResolvedFormID: String] = [:]

    func craftingItemCard(_ item: FormID) -> InventoryItemCard? {
        itemCards[item]
    }

    var craftingRecipes: [CraftingMenuRecipe] = []
    var giftRefusalText: String?
    var craftingStation: CraftingStationInfo?
    var craftingButtonTexts = GameSettingTexts<CraftingButtonText>.vanilla
    var craftingTabTexts = GameSettingTexts<CraftingTabText>.vanilla
    var alchemyIngredients: [CraftingMenuIngredient]?
    var potionCard: InventoryItemCard?
    var potionModelItem: FormID?
    var craftingLineTexts = GameSettingTexts<CraftingLineText>.vanilla
    var enchanterPreview = EnchanterPreview()
    /// The highest magnitude the soul pays for; nil pays for all.
    var affordableMagnitude: Int?
    var enchanterChoices: EnchanterChoices?
    var enchantingTexts = GameSettingTexts<EnchantingMenuText>.vanilla
    var enchantRefusalText: String?
    /// The slider the fake offers once an item and a base are chosen.
    var enchantingSliderOffer: EnchanterSlider?
    var questions: [(text: String, answer: (Bool) -> Void)] = []
    var shoutSteps: [Int: ShoutUnlockStep] = [:]
    var boxes: [String] = []
    var itemMenuBar = ItemMenuBar()

    func showHUDNotification(_ text: String) {
        hudLines.append(text)
    }

    var menuInputConsumer: (any MenuInputConsumer)? {
        self
    }

    func handleMenuInput(_ event: MenuInputEvent) {}
}

extension FakeMenuScreenWorld: TrainingMenuWorld {
    func trainingCard(trainer: ReferenceKey) -> TrainingCard? {
        cards[trainer]
    }

    func train(with trainer: ReferenceKey) -> String? {
        actions.append("train \(trainer)")
        guard trainRefusal == nil, var card = cards[trainer] else { return trainRefusal }
        card.skillLevel += 1
        cards[trainer] = card
        return nil
    }
}

extension FakeMenuScreenWorld: BookMenuWorld {
    func bookContent(_ item: FormID) -> BookContent? {
        books[item]
    }

    func readBook(_ item: FormID) -> String? {
        actions.append("read \(item.rawValue)")
        return bookNotice
    }

    func readTome(_ item: FormID, from _: InventoryHolder) -> Bool {
        tomes.contains(item)
    }

    var carriedBooks: [FormID] {
        books.keys.sorted { $0.rawValue < $1.rawValue }
    }
}

extension FakeMenuScreenWorld: TutorialMenuWorld {
    func helpTopic(_ editorID: String) -> HelpTopic? {
        topics[editorID]
    }

    var helpTopicEditorIDs: [String] {
        topics.keys.sorted()
    }

    func buttonName(forUserEvent event: String) -> String? {
        event == "Activate" ? "E" : nil
    }
}

extension FakeMenuScreenWorld: MagicMenuWorld, GiftMenuWorld, CraftingMenuWorld,
    CraftingMenuEnchanter
{
    var enchanter: any CraftingMenuEnchanter {
        self
    }

    func previewModel(ofItem item: FormID) -> ItemPreviewModel? {
        itemModels[item]
    }

    func modelPath(ofDisplayObject object: ResolvedFormID) -> String? {
        displayObjectModels[object]
    }

    var magicMenuCategories: [ItemListCategory] {
        categories
    }

    func readySpell(at index: Int, leftHand: Bool) -> String {
        actions.append("ready \(index) \(leftHand ? "left" : "right")")
        return "Readied"
    }

    func shoutUnlockStep(at index: Int) -> ShoutUnlockStep? {
        shoutSteps[index]
    }

    func unlockShout(at index: Int) -> ShoutUnlockReply {
        actions.append("unlock \(index)")
        return ShoutUnlockReply(text: "Unlocked", sound: ShoutUnlockReply.learnSingleSound)
    }

    func giftCategories(actor: ReferenceKey, request: GiftMenuRequest) -> [ItemListCategory] {
        categories
    }

    func give(_ row: ItemListRow, actor: ReferenceKey, giving: Bool) -> GiftMove {
        actions.append("give \(row.tag) \(giving)")
        return GiftMove(text: "Gave", moved: giftMoves)
    }

    func answerGiftMenu(token: UInt64, total: Int32) {
        giftAnswers[token] = total
    }

    func giftRefusal(_: FormID, actor _: ReferenceKey, giving _: Bool) -> String? {
        giftRefusalText
    }

    var nearestActor: ReferenceKey? {
        nearestTrainer
    }

    func craft(_ recipe: ResolvedFormID) -> String {
        actions.append("craft \(recipe.objectID)")
        return "Crafted"
    }

    func closeCraftingStation() {
        actions.append("close station")
    }

    func toggleIngredient(_ ingredient: FormID) -> String {
        actions.append("toggle \(ingredient.rawValue)")
        return "Chose"
    }

    func brewChosenIngredients() -> String {
        actions.append("brew")
        return "Brewed"
    }

    func disenchant(_ item: FormID) -> EnchanterAnswer {
        actions.append("disenchant \(item.rawValue)")
        return EnchanterAnswer(text: "Learned", done: true)
    }

    func enchantRefusal(_: EnchanterSelection) -> String? {
        enchantRefusalText
    }

    func enchantingSlider(_ selection: EnchanterSelection) -> EnchanterSlider? {
        guard selection.item != nil, !selection.bases.isEmpty, let offer = enchantingSliderOffer
        else { return nil }
        let value = min(max(1, selection.magnitude ?? offer.maximum), offer.maximum)
        return EnchanterSlider(maximum: offer.maximum, step: offer.step, value: value)
    }

    func preview(of selection: EnchanterSelection) -> EnchanterPreview {
        var preview = enchanterPreview
        if let limit = affordableMagnitude, !selection.bases.isEmpty {
            preview.isAffordable = (selection.magnitude ?? .max) <= limit
        }
        return preview
    }

    func plainItemCard(_ item: FormID) -> InventoryItemCard? {
        itemCards[item]
    }

    func enchant(_ selection: EnchanterSelection) -> EnchanterAnswer {
        actions.append("enchant \(selection.item?.rawValue ?? 0) \(selection.bases.count)")
        return EnchanterAnswer(text: "Enchanted", done: true)
    }

    func confirm(_ text: String, answer: @escaping (Bool) -> Void) {
        questions.append((text, answer))
    }

    func inform(_ text: String) {
        boxes.append(text)
    }
}
