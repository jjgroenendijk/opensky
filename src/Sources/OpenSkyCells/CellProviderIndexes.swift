// Complete index set backing the streamed-cell provider. Keeping this
// assembly outside AppDelegate makes additions testable without app startup.
// `CellProviderIndexes+Load.swift` builds it off the main actor, in stages.

import Metal
import OpenSkyActorPresentation
public import OpenSkyAIPackages
public import OpenSkyAudio
public import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyRendering
public import OpenSkyWeather
public import OpenSkyWorldInterface
public import OpenSkyWorldState

nonisolated public struct CellProviderIndexes {
    /// The load-order magic stores (MGEF, SPEL, SCRL, EQUP, ENCH), decoded off one
    /// shared `RecordIndex` so the plugins are walked once.
    struct MagicIndexes: Sendable {
        let effects: MagicEffectStore
        let spells: SpellStore
        /// SHOU and WOOP, joined to the spell of each word.
        let shouts: ShoutStore
        let equipSlots: EquipSlotStore
        let enchantments: EnchantmentStore
        /// PERK and AVIF ride the same index: perk effects join against the SPEL
        /// store, and the perk trees hang off the AVIF records.
        let perks: PerkStore
        let actorValues: ActorValueInformationStore

        /// `names` turns the string IDs of a localized plugin into the names menus show.
        init(plugins: [(name: String, file: ESMFile)], names: RecordNameLookup = .none) {
            let index = RecordIndex(
                plugins: plugins,
                recordTypes: [
                    "MGEF", "SPEL", "SCRL", "EQUP", "ENCH", "PERK", "AVIF", "SHOU", "WOOP"
                ]
            )
            let effects = MagicEffectStore(index: index, names: names)
            self.effects = effects
            spells = SpellStore(index: index, effects: effects, names: names)
            shouts = ShoutStore(index: index, spells: spells, names: names)
            equipSlots = EquipSlotStore(index: index)
            enchantments = EnchantmentStore(index: index, effects: effects, names: names)
            perks = PerkStore(index: index, spells: spells, names: names)
            actorValues = ActorValueInformationStore(index: index)
        }
    }

    /// Every GMST-derived tuning, resolved off one load of the settings table.
    struct SettingIndexes: Sendable {
        let movement: PlayerMovementConfiguration
        /// A ridden horse's gaits.
        let mountMovement: PlayerMovementConfiguration
        let movementTypes: MovementTypeStore
        let dragonFlight: DragonFlightSettings
        let barter: BarterPricing
        let combat: CombatSettings
        let difficulty: DifficultySettings
        let archery: ArcherySettings
        let detection: DetectionSettings
        let skillAdvancement: SkillAdvancementSettings
        let characterLevel: CharacterLevelSettings
        let level: ActorValueLevelSettings
        let cellReset: CellResetSettings
        let speechChecks: SpeechCheckSettings
        let leveledLists: LeveledListSettings
        /// Kept for `LockTrapData`, which reads the lockpicking settings off it.
        let store: GameSettingStore

        init(plugins: [(name: String, file: ESMFile)]) {
            let settings = GameSettingStore(plugins: plugins)
            let movementTypes = MovementTypeStore(plugins: plugins)
            self.movementTypes = movementTypes
            movement = PlayerMovementConfiguration.resolve(
                store: settings, movementTypes: movementTypes
            )
            mountMovement = .mount(movementTypes: movementTypes, rider: movement)
            dragonFlight = .resolve(movementTypes: movementTypes, settings: settings)
            barter = BarterPricing.resolve(store: settings)
            combat = CombatSettings.resolve(store: settings)
            difficulty = DifficultySettings.resolve(store: settings)
            archery = ArcherySettings.resolve(store: settings)
            detection = DetectionSettings.resolve(store: settings)
            skillAdvancement = SkillAdvancementSettings.resolve(store: settings)
            characterLevel = CharacterLevelSettings.resolve(store: settings)
            level = ActorValueLevelSettings.resolve(store: settings)
            cellReset = CellResetSettings.resolve(store: settings)
            speechChecks = SpeechCheckSettings.resolve(store: settings)
            leveledLists = LeveledListSettings.resolve(store: settings)
            store = settings
        }
    }

    /// The audio and weather stores. They are classes without `Sendable`, so
    /// the loading task builds them itself rather than in a child task.
    struct AudioStores {
        let weather: WeatherSystem?
        let sound: SoundRecordStore
        let footstep: FootstepStore
        let materialTypes: MaterialTypeIndex
        let acousticSpaces: AcousticSpaceStore
        let music: MusicRecordStore

        init(loadOrder: LoadOrderPlugins) {
            weather = WeatherSystem(
                loadOrder: loadOrder, worldspaceEditorID: FirstRenderCell.worldspaceEditorID
            )
            sound = SoundRecordStore(loadOrder: loadOrder)
            footstep = FootstepStore(loadOrder: loadOrder)
            materialTypes = MaterialTypeIndex(loadOrder: loadOrder)
            acousticSpaces = AcousticSpaceStore(loadOrder: loadOrder)
            music = MusicRecordStore(loadOrder: loadOrder)
        }
    }

    /// The `Sendable` record stores, each built in its own child task.
    struct RecordStores: Sendable {
        let dialogue: DialogueStore
        let packages: PackageStore
        let world: WorldRecords
        let equipment: EquipmentCatalog
        let actorValueBaselines: ActorValueBaselineResolver
        let scripted: ScriptedData
        let loadOrder: LoadOrderStores
    }

    /// Globals, locations, and the faction graph.
    struct WorldRecords: Sendable {
        let globals: GlobalStore
        let locations: LocationStore
        let factions: FactionStore
        let relationships: RelationshipStore
        let formLists: FormListStore
        let encounterZones: EncounterZoneStore
        let miscStatSources: MiscStatSources
        /// Built here, off the main actor, because the quest alias search reads it first
        /// while the session start blocks the window.
        let persistentReferences: RuntimeReferenceIndex
    }

    /// Owns the builder, which never reaches the main actor.
    let runner: SerialCellBuildRunner
    /// Shares the builder's FormID index, so the walk over the plugin runs once.
    let placedRecords: PlacedRecordLookup
    let navmeshRoutes: NavmeshRouteMap
    let scriptFileSystem: any GameFileSource
    let scriptFormIDResolver: FormIDResolver
    /// Plugin the item indexes were built from, which magic-item EFID links are
    /// relative to.
    let magicItemPluginName: String
    let tuning: SettingIndexes
    let magic: MagicIndexes
    let audio: AudioStores
    let inventoryBaselines: InventoryBaselineResolver
    let craftingCatalog: CraftingCatalog
    let records: RecordStores

    func makeSession() -> CellSession {
        CellSession(runner: runner, data: makeDataStores())
    }

    private func makeDataStores() -> WorldDataStores {
        var movement = tuning.movement
        movement.stairMaterials = audio.materialTypes.stairMaterials
        var stores = WorldDataStores(
            scriptFormIDResolver: scriptFormIDResolver,
            scriptFileSystem: scriptFileSystem,
            weatherSystem: audio.weather,
            soundStore: audio.sound,
            footstepStore: audio.footstep,
            materialTypes: audio.materialTypes,
            aspcStore: audio.acousticSpaces,
            musicStore: audio.music,
            globalStore: records.world.globals,
            questStore: records.scripted.quests,
            locationStore: records.world.locations,
            dialogueStore: records.dialogue,
            packageStore: records.packages,
            inventoryBaselines: inventoryBaselines,
            actorValueBaselines: records.actorValueBaselines,
            magicEffectStore: magic.effects,
            magicItemPluginName: magicItemPluginName,
            factionStore: records.world.factions,
            formListStore: records.world.formLists,
            movementConfiguration: movement,
            combatSettings: tuning.combat,
            archerySettings: tuning.archery
        )
        stores.rules.detectionSettings = tuning.detection
        stores.rules.equipmentCatalog = records.equipment
        stores.progression.spellStore = magic.spells
        stores.progression.equipSlotStore = magic.equipSlots
        stores.progression.enchantmentStore = magic.enchantments
        stores.progression.perkStore = magic.perks
        stores.rules.relationshipStore = records.world.relationships
        stores.progression.actorValueInformation = magic.actorValues
        stores.progression.skillAdvancementSettings = tuning.skillAdvancement
        stores.progression.characterLevelSettings = tuning.characterLevel
        stores.rules.barterPricing = tuning.barter
        stores.rules.craftingCatalog = craftingCatalog.with(formLists: records.world.formLists)
        stores.shoutStore = magic.shouts
        stores.placedRecords = placedRecords
        stores.navmeshRoutes = navmeshRoutes
        stores.rules.lockTrapData = records.scripted.lockTrap
        stores.storyData = records.scripted.story
        stores.idleStore = records.loadOrder.idles
        stores.rootBehaviors = records.loadOrder.rootBehaviors
        stores.effectRecords = records.loadOrder.effects
        stores.presentationRecords = records.loadOrder.presentation
        stores.menuRecords = records.loadOrder.menus
        stores.difficultySettings = tuning.difficulty
        stores.rules.cellResetSettings = tuning.cellReset
        stores.rules.encounterZoneStore = records.world.encounterZones
        stores.speechCheckSettings = tuning.speechChecks
        stores.miscStatSources = records.world.miscStatSources
        stores.persistentReferences = records.world.persistentReferences
        stores.gameSettings = tuning.store
        stores.mountMovementConfiguration = tuning.mountMovement
        stores.movementTypes = tuning.movementTypes
        stores.dragonFlightSettings = tuning.dragonFlight
        return stores
    }
}

nonisolated extension CellProviderIndexes {
    /// Lock, trap, quest, scene, and story-manager data: what quest and trap scripts
    /// act on. Quests, scenes, and story nodes come from every active plugin.
    struct ScriptedData: Sendable {
        let lockTrap: LockTrapData
        let story: StoryData
        let quests: QuestStore

        init(
            _ plugins: [(name: String, file: ESMFile)],
            _ file: ESMFile,
            _ pluginName: String,
            _ settings: GameSettingStore
        ) {
            lockTrap = LockTrapData.load(
                plugins: plugins, baseFile: file, baseName: pluginName, settings: settings
            )
            story = StoryData.load(plugins: plugins, settings: settings)
            quests = QuestStore(plugins: plugins)
        }
    }

    /// Stores built over the whole active load order.
    struct LoadOrderStores: Sendable {
        let idles: IdleStore
        let rootBehaviors: [String: String]
        let effects: EffectRecordStore
        let presentation: PresentationRecordStore
        let menus: MenuRecordData
    }
}
