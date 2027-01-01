// App side of `InventoryCoordinator` and `VendorCoordinator`: builds them from
// the provider, routes the use key, and answers `InventoryWorld` and
// `VendorWorld` from the session systems. The rules live in the coordinators
// (docs/opensky/core/coordinators.md).

import OpenSkyAIPackages
public import OpenSkyCells
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventory
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldConditions
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What `InventoryWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol InventoryWorldHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var containerMenu: any ContainerMenuPort { get }
    var crime: any CrimePort { get }
    var furniture: any FurniturePort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var menuScreens: any MenuScreensPort { get }
    var mapWorld: any MapWorldPort { get }
    var messages: any MessageCoordinatorPort { get }
    var messageWorld: any MessageWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Answers `InventoryWorld` and `VendorWorld` from the session systems `game` owns.
/// Every host an `InventoryWorldAdapter` part reads, all one object.
public typealias InventoryWorldHosts =
    InventoryCommandsHost & InventoryDropsHost & InventoryPerksHost &
    InventoryPickpocketHost & InventoryReadoutsHost & InventoryRecipesHost & InventoryVendorHost &
    InventoryWorldHost

public final class InventoryWorldAdapter {
    public let game: any InventoryWorldHost

    let hosts: any InventoryWorldHosts

    public var readouts: InventoryReadoutsAdapter {
        InventoryReadoutsAdapter(
            game: hosts
        )
    }

    var drops: InventoryDropsAdapter {
        InventoryDropsAdapter(game: hosts)
    }

    public var pickpocket: InventoryPickpocketAdapter {
        InventoryPickpocketAdapter(
            game: hosts
        )
    }

    public var perks: InventoryPerksAdapter {
        InventoryPerksAdapter(game: hosts)
    }

    public var recipes: InventoryRecipesAdapter {
        InventoryRecipesAdapter(game: hosts)
    }

    public var vendor: InventoryVendorAdapter {
        InventoryVendorAdapter(game: hosts)
    }

    public var papyrus: InventoryPapyrusAdapter {
        InventoryPapyrusAdapter(game: hosts)
    }

    /// Builds the session's item runtime, texts, and vendors from the loaded data.
    public var sessions: InventorySessionBuilder {
        InventorySessionBuilder(game: hosts)
    }

    let interactions: InventoryInteractions

    public init(game: some InventoryWorldHosts) {
        hosts = game
        self.game = game
        interactions = InventoryInteractions(hosts: game)
    }
}

extension InventoryWorldAdapter: InventoryWorld {
    public var crosshairInteraction: PlacedInteraction? {
        interactions.crosshairInteraction
    }

    public func noteItemSold(_ item: FormID) {
        guard
            let bridge = hosts.scripts.bridge, let base = bridge.referenceKey(forFormID: item)
        else { return }
        bridge.queueItemSold(base: base, by: .player)
    }

    public func isBook(_ base: FormID) -> Bool {
        interactions.isBook(base)
    }

    public func shownOwner(of interaction: PlacedInteraction) -> String? {
        interactions.shownOwner(of: interaction)
    }

    public func questDisplayName(of interaction: PlacedInteraction) -> String? {
        interactions.questDisplayName(of: interaction)
    }

    public func questName(_ text: ItemQuestText, baseName: String) -> String? {
        game.messageWorld.text(
            of: QuestDisplayName(message: text.message, quest: text.quest, run: text.run),
            baseName: baseName
        )
    }

    public func pickpocketSkill(of key: ReferenceKey) -> Float? {
        pickpocket.pickpocketSkill(of: key)
    }

    public func actorValue(_ index: Int32, of key: ReferenceKey) -> Float? {
        pickpocket.actorValue(index, of: key)
    }

    public func isPlayerTeammate(_ key: ReferenceKey) -> Bool {
        pickpocket.isPlayerTeammate(key)
    }

    public func hadBody(_ key: ReferenceKey) -> Bool {
        pickpocket.game.scripts.bridge?.scriptedState(of: key)
            .flag(ScriptedStateName.hadBody) == true
    }

    public func isDead(_ key: ReferenceKey) -> Bool {
        pickpocket.isDead(key)
    }

    public func isFighting(_ key: ReferenceKey) -> Bool {
        pickpocket.game.actorWorld.isInCombat(key)
    }

    public func leavesWeaponsOut(_ key: ReferenceKey) -> Bool {
        pickpocket.game.packages.leavesWeaponsOut(key)
    }

    public func carryWeight(of key: ReferenceKey) -> Float? {
        pickpocket.carryWeight(of: key)
    }
}

extension InventoryWorldAdapter {
    public var commands: InventoryCommandRunner {
        InventoryCommandRunner(game: hosts)
    }

    /// Runs the commands an inventory or lock action returned, then hands back its answer.
    @discardableResult
    public func run<Value>(_ result: InventoryResult<Value>) -> Value {
        commands.run(result)
    }

    public func run(_ commands: [InventoryCommand]) {
        self.commands.run(commands)
    }
}

extension InventoryWorldAdapter: RecipeConditionChecking {}

extension InventoryWorldAdapter: VendorWorld {}

extension InventoryWorldAdapter: PapyrusInventoryBridge {}

extension InventoryWorldAdapter: PapyrusAlchemyBridge {}

extension InventoryWorldAdapter: InventoryWorldPort {}

/// Builds the inventory session data from the loaded data stores.
public struct InventorySessionBuilder {
    let game: any InventoryWorldHosts

    /// Nil without inventory baselines: then there is no item runtime.
    public func sessionData(
        provider: WorldDataStores, streamer: any CellStreamerPort, store: WorldStateStore
    ) -> InventorySessionData? {
        guard let baselines = provider.inventoryBaselines else { return nil }
        let settings = provider.gameSettings
        baselines.items.enchantedValueSettings = EnchantedValueSettings.resolve(store: settings)
        baselines.items.isSurvivalMode = { [weak game] in
            game?.runtimeState.isSurvivalMode == true
        }
        baselines.items.miscPotionKeyword = provider.rules.craftingCatalog?.categories.forgeKeyword
        var inventory = InventoryRuntime(store: store, baselines: baselines)
        inventory.startsDead = { [weak streamer] key in
            let entry = streamer?.referenceEntry(key: key)
                ?? streamer?.pluginPlacement(of: key)?.entry
            return entry?.placedActor?.startsDead == true
        }
        inventory.scriptedItems.isScripted = Self.scriptedItems(of: streamer)
        var data = InventorySessionData(items: WorldItemRuntime(
            inventory: inventory,
            references: streamer,
            crime: game.crime.reporter
        ))
        if let distance = settings.number("fPlayerDropDistance") {
            data.items.dropDistance = distance
        }
        data.equipment = provider.rules.equipmentCatalog
        data.crafting = provider.rules.craftingCatalog
        data.rules.barterPricing = provider.rules.barterPricing
        data.rules.cellReset = provider.rules.cellResetSettings
        data.rules.pickpocket = PickpocketSettings.resolve(store: settings)
        data.rules.gearScore = GearScoreSettings.resolve(store: settings)
        data.rules.craftingSkillUse = CraftingSkillUseSettings.resolve(store: settings)
        data.texts = texts(provider: provider)
        data.alchemy.effects = provider.magicEffectStore
        data.alchemy.pluginName = provider.magicItemPluginName ?? FormIDResolver.loadOrderSpaceName
        data.alchemy.settings = AlchemySettings.resolve(store: settings)
        data.alchemy.texts = alchemyTexts
        data.locks.settings = provider.rules.lockTrapData.lockpicking
        data.locks.lockpickItem = provider.rules.lockTrapData.lockpickItem
        data.locks.texts = LockTexts.resolve(store: settings) { [game] in game.mapWorld.text($0) }
        return data
    }

    /// Reads each record once, because every item of every loaded holder is asked for.
    private static func scriptedItems(of streamer: any CellStreamerPort) -> (FormID) -> Bool {
        var known: [FormID: Bool] = [:]
        return { [weak streamer] item in
            if let isScripted = known[item] {
                return isScripted
            }
            guard let records = streamer?.placedRecords else { return false }
            let isScripted = records.scripts(ofBase: item).contains { !$0.isRemoved }
            known[item] = isScripted
            return isScripted
        }
    }

    private func texts(provider: WorldDataStores) -> InventoryTexts {
        let settings = provider.gameSettings
        let text: GameTextResolver = { [game] in game.mapWorld.text($0) }
        var texts = InventoryTexts()
        texts.activation = game.mapWorld.settingTexts()
        texts.crafting = game.mapWorld.settingTexts()
        texts.menu = InventoryMenuTexts.resolve(store: settings, text: text)
        texts.trade = TradeTexts.resolve(store: settings, text: text)
        texts.soul = SoulTexts.resolve(store: settings, text: text)
        texts.tempering = TemperingTexts.resolve(store: settings, text: text)
        texts.missingName = InventoryTexts.missingName(store: settings, text: text)
        return texts
    }

    /// The lab's notices, from the load order's strings.
    private var alchemyTexts: AlchemyTexts {
        let records = game.mapWorld.records
        func text(_ name: String, _ fallback: String) -> String {
            game.mapWorld.text(records?.menuTexts[name]) ?? fallback
        }
        let vanilla = AlchemyTexts.vanilla
        var texts = AlchemyTexts(
            potionPrefix: text("sCreatedPotionNamePrefix", vanilla.potionPrefix),
            poisonPrefix: text("sCreatedPoisonNamePrefix", vanilla.poisonPrefix),
            failed: text("sPotionCreationFailed", vanilla.failed)
        )
        texts.created = text("sCreated", vanilla.created)
        texts.discoveredEffects = text("sDiscoveredEffects", vanilla.discoveredEffects)
        texts.discoveredByEating = text(
            "sDiscoveredIngredientEffectEating", vanilla.discoveredByEating
        )
        return texts
    }

    /// Nil without a FACT and FLST index. The memberships are read at call time.
    public static func vendorCore(provider: WorldDataStores) -> VendorCore? {
        guard
            let factionStore = provider.factionStore,
            let formLists = provider.formListStore
        else { return nil }
        return VendorCore(
            resolver: VendorResolver(factions: factionStore, formLists: formLists),
            itemPluginName: provider.magicItemPluginName
        )
    }
}
