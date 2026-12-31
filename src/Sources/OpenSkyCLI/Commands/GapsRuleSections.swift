// The `gaps` sections over game rules the engine runs: Papyrus events, game settings,
// and AI package procedures.

import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCamera
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension GapsGatherer {
    func events() -> GapSection {
        RuleSections(owner: self).events()
    }

    func settings() throws -> GapSection {
        try RuleSections(owner: self).settings()
    }

    func packages() -> [GapSection] {
        RuleSections(owner: self).packages()
    }

    /// Runs every settings reader against a store that logs what it asks for. A new
    /// reader goes here; the `game_setting_reader` lint rule names the files.
    static func settingsRead(plugins: LoadOrderPlugins) -> Set<String> {
        var store = GameSettingStore(plugins: plugins.plugins.map { ($0.name, $0.file) })
        let log = GameSettingReadLog()
        store.readLog = log
        ActorSettingReaders.read(store: store)
        MagicSettingReaders.read(store: store)
        RuleSettingReaders.read(store: store)
        SettingTextReaders.read(store: store)
        MenuTextReaders.read(store: store)
        WorldSettingReaders.read(store: store)
        return log.editorIDs
    }
}

extension GapsGatherer {
    /// The readers of combat, AI package, and NPC settings.
    enum ActorSettingReaders {
        static func read(store: GameSettingStore) {
            _ = ArcherySettings.resolve(store: store)
            _ = CombatSettings.resolve(store: store)
            _ = WeaponDamageSettings.resolve(store: store)
            _ = PowerAttackSettings.resolve(store: store)
            _ = StaggerSettings.resolve(store: store)
            _ = DangerSettings.resolve(store: store)
            _ = FriendlyFireSettings.resolve(store: store)
            _ = CombatAISettings.resolve(store: store)
            _ = DoorSettings.resolve(store: store)
            _ = AggroWarningSettings.resolve(store: store)
            _ = SpeechTimerSettings.resolve(store: store)
            _ = MeleeSkillUseSettings.resolve(store: store)
            _ = ArrowSettings.resolve(store: store)
            _ = SandboxSettings.resolve(store: store)
            _ = ShoutPackageAim.toleranceDegrees(store: store)
            _ = BumpReactionSettings.resolve(store: store)
            _ = FollowSettings.resolve(store: store)
            _ = FlightDistances.resolve(store: store)
            _ = FurnitureArrivalSettings.resolve(store: store)
            _ = FollowerCommandSettings.resolve(store: store)
            _ = DeathSettings.resolve(store: store)
            _ = ImpulseSettings.resolve(store: store)
            _ = ExplosionImageSpaceSwap.resolve(store: store)
            _ = WaterImpactSettings.resolve(store: store, text: { _ in nil })
            _ = FallDamageSettings.resolve(store: store)
            _ = PainSettings.resolve(store: store)
            _ = CameraShakeSettings.resolve(store: store)
            _ = BloodEffectSettings.resolve(store: store)
            _ = SharedEffectModels.resolve(store: store)
        }
    }

    /// The readers of spell, shout, enchanting, and alchemy settings.
    enum MagicSettingReaders {
        static func read(store: GameSettingStore) {
            _ = HazardLaunchSettings.resolve(store: store)
            _ = SoulTrapSettings.resolve(store: store)
            _ = EnchantingSettings.resolve(store: store)
            _ = ShoutSettings.resolve(store: store)
            _ = ShoutRumbleSettings.resolve(store: store)
            _ = RuneSettings.resolve(store: store)
            _ = SummonSettings.resolve(store: store)
            _ = MagicHoldSettings.resolve(store: store)
            _ = SpellCostSettings.resolve(store: store)
            _ = MagicWorldSettings.resolve(store: store)
            _ = AlchemySettings.resolve(store: store)
            _ = EnchantedValueSettings.resolve(store: store)
        }
    }

    /// The readers of the other game rule settings.
    enum RuleSettingReaders {
        static func read(store: GameSettingStore) {
            _ = TrainingSettings.resolve(store: store)
            _ = CraftingSkillUseSettings.resolve(store: store)
            _ = HeadTrackingSettings.resolve(store: store)
            _ = IdleMarkerSettings.resolve(store: store)
            _ = FaceAnimationSettings.resolve(store: store)
            _ = FaceMorphCounts.resolve(store: store)
            _ = DifficultySettings.resolve(store: store)
            _ = ActorValueLevelSettings.resolve(store: store)
            _ = BarterPricing.resolve(store: store)
            _ = CharacterLevelSettings.resolve(store: store)
            _ = MenuMapSettings(store: store)
            _ = SkillAdvancementSettings.resolve(store: store)
            _ = SocialSettings.resolve(store: store)
            _ = SpeechCheckSettings.resolve(store: store)
            _ = GearScoreSettings.resolve(store: store)
            _ = PickpocketSettings.resolve(store: store)
            _ = LockpickingSettings.resolve(store: store)
            _ = DetectionSettings.resolve(store: store)
            _ = PlayerMovementConfiguration.resolve(store: store)
            _ = MountSettings.resolve(store: store)
            _ = RegenerationSettings.resolve(store: store)
            _ = StaminaSettings.resolve(store: store)
            _ = BreathSettings.resolve(store: store)
            _ = MovementSpeedSettings.resolve(store: store)
            _ = TitleMenuSettings.resolve(store: store)
            _ = DragonFlightSettings.resolve(movementTypes: .empty, settings: store)
            _ = CellResetSettings.resolve(store: store)
            _ = CrimeSettings.resolve(store: store)
            _ = VendorRestockSettings.resolve(store: store)
            _ = StealthPointSettings.resolve(store: store)
            _ = KillCamSettings.resolve(store: store)
            _ = LeveledListSettings.resolve(store: store)
            _ = SkySettings.resolve(store: store)
            _ = InvisibilityRefraction.maximum(store: store)
        }
    }

    /// Every text a feature shows, from its own reader or a `GameSettingTexts` key enum.
    enum SettingTextReaders {
        static func read(store: GameSettingStore) {
            _ = CalendarTexts.resolve(store: store)
            _ = TopicSubtypeTexts.resolve(store: store)
            _ = MagicTexts.resolve(store: store)
            _ = CrimeTexts.resolve(store: store)
            _ = InventoryMenuTexts.resolve(store: store)
            _ = InventoryTexts.missingName(store: store)
            _ = ProgressionTexts.resolve(store: store)
            _ = ItemNoticeTexts.resolve(store: store)
            _ = SaveTexts.resolve(store: store)
            _ = TradeTexts.resolve(store: store)
            _ = SoulTexts.resolve(store: store)
            _ = LockTexts.resolve(store: store)
            _ = TemperingTexts.resolve(store: store)
            _ = GameSettingTexts<RestText>.resolve(store: store)
            _ = GameSettingTexts<WorldRefusalText>.resolve(store: store)
            _ = GameSettingTexts<ActorResourcePath>.resolve(store: store)
            _ = GameSettingTexts<ActivationText>.resolve(store: store)
            _ = GameSettingTexts<SaveNoticeText>.resolve(store: store)
            _ = GameSettingTexts<CastNoticeText>.resolve(store: store)
            _ = GameSettingTexts<MagicHitNoticeText>.resolve(store: store)
            _ = GameSettingTexts<EnchantingMenuText>.resolve(store: store)
            _ = GameSettingTexts<ControlRefusalText>.resolve(store: store)
            _ = GameSettingTexts<QuestNoticeText>.resolve(store: store)
            _ = GameSettingTexts<PronounText>.resolve(store: store)
            _ = GameSettingTexts<TextReplacementText>.resolve(store: store)
            _ = GameSettingTexts<GenderText>.resolve(store: store)
            _ = GameSettingTexts<PlayerNameText>.resolve(store: store)
            _ = GameSettingTexts<PlayerDeathText>.resolve(store: store)
            _ = GameSettingTexts<GamepadNoticeText>.resolve(store: store)
            _ = GameSettingTexts<ActivationRefusalText>.resolve(store: store)
            _ = GameSettingTexts<ItemRefusalText>.resolve(store: store)
            _ = GameSettingTexts<WorldNoticeText>.resolve(store: store)
            _ = GameSettingTexts<PoisonText>.resolve(store: store)
            _ = GameSettingTexts<PickpocketText>.resolve(store: store)
            _ = GameSettingTexts<TeammateTradeText>.resolve(store: store)
        }
    }

    /// The menus' own texts, each from a `GameSettingTexts` key enum.
    enum MenuTextReaders {
        static func read(store: GameSettingStore) {
            _ = GameSettingTexts<CraftingRefusalText>.resolve(store: store)
            _ = GameSettingTexts<CraftingButtonText>.resolve(store: store)
            _ = GameSettingTexts<SkillsMenuText>.resolve(store: store)
            _ = GameSettingTexts<MessageBoxText>.resolve(store: store)
            _ = GameSettingTexts<PlayerMarkerText>.resolve(store: store)
            _ = GameSettingTexts<HUDItemStatText>.resolve(store: store)
            _ = GameSettingTexts<FollowerCommandText>.resolve(store: store)
            _ = GameSettingTexts<RechargeText>.resolve(store: store)
            _ = GameSettingTexts<ShoutMenuText>.resolve(store: store)
            _ = GameSettingTexts<CraftingTabText>.resolve(store: store)
            _ = GameSettingTexts<CraftingLineText>.resolve(store: store)
            _ = GameSettingTexts<ActivationChoiceText>.resolve(store: store)
            _ = GameSettingTexts<CraftingCategoryText>.resolve(store: store)
            _ = GameSettingTexts<CraftingMenuText>.resolve(store: store)
        }
    }
}

extension GapsGatherer {
    /// The readers of settings for world streaming and the objects in it.
    enum WorldSettingReaders {
        static func read(store: GameSettingStore) {
            _ = LargeReferenceSettings.resolve(store: store)
            _ = GrabSettings.resolve(store: store)
            _ = ClothSettings.resolve(store: store)
            _ = WaterCubeMapSettings.resolve(store: store)
            _ = AttachNodeSettings.resolve(store: store)
            _ = ParticleArraySettings.resolve(store: store)
        }
    }
}

extension GapsGatherer {
    /// Gathers the event, package, and setting gap sections.
    struct RuleSections {
        let owner: GapsGatherer
    }
}

extension GapsGatherer.RuleSections {
    func events() -> GapSection {
        let loader = PexScriptLoader(fileSystem: owner.fileSystem)
        let files = loader.scriptPaths().compactMap { try? loader.load($0) }
        let census = PapyrusEventCensus(files: files)
        return GapSection(
            title: "Papyrus events", unit: "events", counts: census.handlers,
            handled: PapyrusEventCensus.isSent, usesUnit: "scripts that handle it",
            notes: [
                "\(census.declaredEventCount) events the engine classes declare, "
                    + "\(census.handlers.uses.count) handled by some script"
            ]
        )
    }

    func packages() -> [GapSection] {
        let census = PackageProcedureCensus(store: PackageStore(loadOrder: owner.plugins))
        return [
            GapSection(
                title: "AI package procedures", unit: "procedures", counts: census.procedures,
                handled: PackageProcedureCensus.isRunnable, usesUnit: "packages",
                notes: [
                    "\(census.packageCount) packages; a package runs one procedure of its tree"
                ]
            ),
            GapSection(
                title: "AI packages that do not resolve", unit: "failure kinds",
                failures: census.failures, usesUnit: "packages"
            )
        ]
    }

    func settings() throws -> GapSection {
        var defined = GapCounts()
        for plugin in try owner.requirePlugins().plugins {
            let store = GameSettingStore(plugins: [(name: plugin.name, file: plugin.file)])
            for resolved in store.values.values {
                defined.add(resolved.setting.editorID)
            }
        }
        let read = GapsGatherer.settingsRead(plugins: owner.plugins)
        let unused = defined.uses.keys.filter { GameSettingsUnused.reason(for: $0) != nil }
        return GapSection(
            title: "Game settings", unit: "settings", counts: defined,
            handled: {
                read.contains($0.lowercased()) || $0.hasPrefix(MenuRecordData.statsPrefix)
                    || MenuRecordData.isMenuText($0) || GameSettingsUnused.reason(for: $0) != nil
            },
            usesUnit: "plugins that set it",
            notes: [
                "done means a settings reader asks for it; \(read.count) names asked for",
                "\(unused.count) more are done: the game never uses them (GameSettingsUnused)"
            ]
        )
    }
}
