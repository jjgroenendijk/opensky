import Foundation

// The Menu adapters read their records through the port and their time from the clock.

import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLaunch
@testable import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyQuestsInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct MenuRecordReadsTests {
    private typealias Fixture = ESMFixture
    private let host = MenuHost()
    private let records = FakeMenuRecords()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)

    private func menus(at seconds: Double = 0) -> MenuWorldAdapter {
        MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: seconds) })
    }

    @Test func withoutRecordsTheReadsFallBack() {
        let map = MapWorldAdapter(game: host)
        #expect(map.settingTexts(SkillsMenuText.self) == .vanilla)
        let messages = MessageWorldAdapter(game: host, stage: nil, now: { Date() })
        #expect(messages.systemMenuTopics(.help).isEmpty)
        #expect(menus().skillsRace.perkSkySource == nil)
        #expect(menus().recordFlags(of: .player) == nil)
        #expect(menus().recordFlags(of: Self.actor) == nil)
        #expect(menus().attacks(of: .player).isEmpty)
        #expect(menus().shortName(ofBase: FormID(0x40)) == nil)
        #expect(menus().raceName(ofBase: FormID(0x40)) == nil)
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<PlayerNameText>.vanilla
        #expect(menus().playerNameAndRace.name == "Prisoner")
        let loading = LoadingScreenWorldAdapter(game: host, stage: nil, clock: { Date() })
        #expect(loading.assetLoaders.cameraPathLoader() == nil)
    }

    @Test func recordsGiveTheFileReads() {
        host.menuRecords = records
        #expect(menus().skillsRace.perkSkySource != nil)
        let loading = LoadingScreenWorldAdapter(game: host, stage: nil, clock: { Date() })
        #expect(loading.assetLoaders.cameraPathLoader() != nil)
        #expect(menus().leveledActorBase(of: Self.actor, base: FormID(0x40)) == nil)
    }

    @Test func aTalkingActivatorHasItsRecordsVoice() throws {
        let file = try Fixture.plugin(records: [
            Fixture.recordBytes("TACT", formID: 0x60, fields: [("VNAM", Fixture.u32(0x70))]),
            Fixture.recordBytes("ACTI", formID: 0x61, fields: [("VNAM", Fixture.u32(0x71))])
        ])
        #expect(menus().voiceType(ofBase: FormID(0x60)) == nil)
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("base.esm", file)])
        )
        #expect(menus().voiceType(ofBase: FormID(0x60)) == FormID(0x70))
        #expect(menus().voiceType(ofBase: FormID(0x61)) == nil, "not a talking activator")
    }

    /// Each word slot with a spell, so scripts can tell a shout's first and last word.
    @Test func theShoutWordSlotsListEachWordThatCasts() throws {
        let store = try ShoutStore(plugins: [("Base.esm", ShoutPluginFixture.plugin())])
        let shout = try #require(store.resolve(
            FormID(ShoutPluginFixture.Form.shout), fromPlugin: "Base.esm"
        ))
        let key = ReferenceKey.plugin(name: "base.esm", objectID: ShoutPluginFixture.Form.shout)
        host.fakeMagic.shouts = [key: shout]
        #expect(menus().shoutWordSlots()[key] == [
            .plugin(name: "base.esm", objectID: ShoutPluginFixture.Form.word1),
            .plugin(name: "base.esm", objectID: ShoutPluginFixture.Form.word2),
            nil
        ])
    }

    /// docs/skyrim/progression/statistics.md, Favourites: the weapon's name joins the magic ones.
    @Test func theJournalFavoritesNameTheMostUsedWeapon() {
        let magicMenu = host.fakeMagic.magicMenu
        magicMenu.favoriteTextsResult = ["Favorite Spell": "Flames"]
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.localFormIDResult = FormID(0x139B9)
        host.fakeScripts.bridge = bridge
        host.fakeInventory.nameResult = "Iron Sword"
        var stats = MiscStatsState()
        stats.noteUse(.weapon, of: Self.actor)
        #expect(menus().journalFavorites(stats) == [
            "Favorite Spell": "Flames", "Favorite Weapon": "Iron Sword"
        ])
    }

    @Test func aFailedMoveLiftsItsCoverOnTheClock() throws {
        host.fakeAgentWorld.teleportJobToAgentTeleportTargetError = AgentFailure(
            .invalidArgument, "no cell"
        )
        try menus(at: 7).newGame.startNewGame(
            LaunchNewGame(start: .cell("NoSuchCell"), opensRaceMenu: false)
        )
        #expect(host.fakeLoadingScreens.beginLoadCalls == [7])
        #expect(host.fakeLoadingScreens.loadFinishedCalls == [7])
        #expect(host.fakeHud.showNotificationCalls == ["Move: no cell"])
    }

    @Test func messagesTickOnTheWallClock() {
        MessageWorldAdapter.tick(host, now: { Date(timeIntervalSinceReferenceDate: 5) })
        #expect(host.fakeMessages.tickCalls == [5])
        #expect(host.fakeSubtitles.advanceCalls == [5])
    }

    @Test func installedContentListsTheMessagesOfTheCreationList() throws {
        let file = try Fixture.plugin(records: [
            Fixture.recordBytes("DOBJ", formID: 0x31, fields: [
                ("DNAM", Data("HMCC".utf8) + Fixture.u32(0x60))
            ]),
            Fixture.recordBytes("FLST", formID: 0x60, fields: [("LNAM", Fixture.u32(0x50))]),
            Fixture.recordBytes("MESG", formID: 0x50, fields: [
                ("FULL", Fixture.zstring("Fishing")), ("DESC", Fixture.zstring("Cast.\rReel."))
            ])
        ])
        let plugins = [("base.esm", file)]
        records.menuRecords = MenuRecordData(
            loadOrder: LoadOrderPlugins(plugins), settings: GameSettingStore(plugins: [])
        )
        records.formListStore = FormListStore(plugins: plugins)
        records.presentationRecords = PresentationRecordStore(plugins: plugins)
        host.menuRecords = records
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        let messages = MessageWorldAdapter(game: host, now: { Date() })
        #expect(messages.systemMenuTopics(.installedContent) == [
            SystemMenuTopic(title: "Fishing", text: "Cast. Reel.")
        ])
    }

    @Test func aMessageOwnedByAQuestBuildsWithoutQuests() throws {
        let owner = Fixture.recordBytes("MESG", formID: 0x51, fields: [
            ("DESC", Fixture.zstring("Owner"))
        ])
        let message = Fixture.recordBytes("MESG", formID: 0x50, fields: [
            ("DESC", Fixture.zstring("Hello")), ("QNAM", Fixture.u32(0x51))
        ])
        let art = Fixture.recordBytes("STAT", formID: 0x52, fields: [
            ("MODL", Fixture.zstring("Magic\\Fire.nif"))
        ])
        records.presentationRecords = try PresentationRecordStore(
            plugins: [("base.esm", Fixture.plugin(records: [owner, message, art]))]
        )
        host.menuRecords = records
        let model = MenuScreensWorldAdapter(game: host).modelPath(
            ofDisplayObject: ResolvedFormID(plugin: "base.esm", objectID: 0x52)
        )
        #expect(model == "Magic\\Fire.nif")
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        let messages = MessageWorldAdapter(game: host, now: { Date() })
        let built = messages.buildMessage(.plugin(name: "base.esm", objectID: 0x50), arguments: [])
        #expect(built != nil)
    }

    @Test func aStoredAliasObjectIsNamedFromItsOwnRecord() throws {
        let item = FormID(0x40)
        let plugin = Fixture.tes4() + Fixture.topGroup("MISC", contents: Fixture.record(
            "MISC", formID: item.rawValue, data: Fixture.field("EDID", Fixture.zstring("Cup"))
                + Fixture.field("FULL", Fixture.zstring("Cup"))
                + Fixture.field("MODL", Fixture.zstring("Clutter\\Cup.nif"))
                + Fixture.field("DATA", InventoryFixture.valueWeightData(value: 1, weight: 1))
        ))
        let inventory = FakeInventoryRuntimePort()
        inventory.baselinesValue = try InventoryBaselineResolver.build(
            from: ESMFile(data: plugin)
        )
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory = inventory
        host.fakeInventory.runtime = runtime
        host.fakeMapWorld.textValueKindResult = "Cup"
        #expect(menus().name(of: item) == "Cup")
        host.fakeMapWorld.textValueKindResult = nil
        #expect(menus().name(of: FormID(0x41)) == nil)
        let screens = MenuScreensWorldAdapter(game: host)
        #expect(screens.previewModel(ofItem: item) == ItemPreviewModel(path: "Clutter\\Cup.nif"))
        #expect(screens.previewModel(ofItem: FormID(0x41)) == nil)
        host.menuRecords = records
        #expect(menus().storedNPC(of: Self.actor, base: item) == item)
    }
}

extension MenuRecordReadsTests {
    @Test func aMarkerWithoutRecordsIsEnabledAndThePlayerHasNoSites() throws {
        let host = MenuHost()
        let map = MapWorldAdapter(game: host)
        let marker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x212)
        #expect(map.playerMarkerSites().isEmpty)
        #expect(map.isMarkerEnabled(marker))
        let plugin = try ESMFile(data: CellSceneFixture().doorPairPlugin())
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", plugin)])
        )
        #expect(map.isMarkerEnabled(marker))
        host.fakeWorldState.deltaResult = ReferenceStateDelta(
            components: [.enableState: .enableState(.disabled)]
        )
        #expect(!map.isMarkerEnabled(marker))
    }

    @Test func aConnectedGamepadCounts() {
        let host = MenuHost()
        let pads = FakeGamepadMonitorPort()
        host.fakeMenuRouter.gamepads = pads
        let messages = MessageWorldAdapter(game: host, now: { Date() })
        #expect(!messages.usesGamepad)
        pads.count = 1
        #expect(messages.usesGamepad)
    }

    /// The files of the player's race are the tint masks and the head parts of its sex.
    @Test func thePrecacheReadsTheFilesOfThePlayersRace() throws {
        let host = MenuHost()
        let stores = FakeMenuRecords()
        host.menuRecords = stores
        let menus = MenuWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        #expect(menus.skillsRace.raceMenuFiles().isEmpty)
        let index = Data([1, 0])
        var flags = Data(count: 0x20)
        flags.appendUInt32(1)
        let race = ESMFixture.record(
            "RACE", formID: 0x20,
            data: ESMFixture.field("EDID", ESMFixture.zstring("NordRace"))
                + ESMFixture.field("DATA", flags)
                + ESMFixture.field("NAM0", Data()) + ESMFixture.field("MNAM", Data())
                + ESMFixture.field("TINI", index)
                + ESMFixture.field("TINT", ESMFixture.zstring("mask.dds"))
        )
        host.fakeMapWorld.records = try MenuRecordData(
            loadOrder: LoadOrderPlugins([("Base.esm", ESMFixture.plugin(records: [race]))]),
            settings: GameSettingStore(plugins: [])
        )
        host.fakeWorldState.componentResult = PlayerIdentityState(
            race: FormID(0x20), isFemale: false, name: "Prisoner"
        )
        #expect(menus.skillsRace.raceMenuFiles() == ["textures/mask.dds"])
        menus.setRaceMenuPrecached(true)
        #expect(menus.skillsRace.state.isRaceMenuPrecached)
        menus.setRaceMenuPrecached(true)
        menus.setRaceMenuPrecached(false)
        #expect(!menus.skillsRace.state.isRaceMenuPrecached)
    }
}
