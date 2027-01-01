// The Inventory world adapter answers the coordinators from the session ports.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventory
@testable import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkyMenusInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct InventoryWorldAdapterTests {
    private let host = InventoryHost()
    private var adapter: InventoryWorldAdapter {
        InventoryWorldAdapter(game: host, stage: nil)
    }

    private static let item = FormID(0x30)
    private static let key = InventoryAdapterFixture.key

    @Test func withoutRuntimesTheReadoutsAnswerNothing() {
        #expect(adapter.questItemBases(exceptOfQuestsHolding: nil).isEmpty)
        #expect(!adapter.hidesQuestItems)
        #expect(adapter.dropPlacement(of: nil) == nil)
        #expect(adapter.nearestActorEntry() == nil)
        #expect(adapter.gameDaysPassed == nil)
        #expect(adapter.gameMonth == nil)
        #expect(adapter.playerSpeechSkill() == nil)
        #expect(adapter.pickpocketSkill(of: Self.key) == nil)
        #expect(adapter.carryWeight(of: .player) == nil)
        #expect(adapter.actorValue(6, of: Self.key) == nil)
        #expect(adapter.skillLevel(at: 0) == nil)
        #expect(adapter.itemKeywords(of: Self.item) == nil)
        #expect(adapter.hourOfDay == nil)
        #expect(adapter.totalGameHours == nil)
        #expect(!adapter.detectsPlayer(Self.key))
        #expect(adapter.pickpocketCaughtDay(of: Self.key) == nil)
    }

    /// The target detects the thief, and the thief detects the target.
    @Test func aRevealReachesPerceptionBothWays() {
        let perception = FakePerceptionRuntimePort()
        host.fakePerception.runtime = perception
        adapter.revealPlayer(to: Self.key)
        #expect(perception.revealCalls.map(\.target) == [.player, Self.key])
        #expect(perception.revealCalls.map(\.observer) == [Self.key, .player])
    }

    @Test func theTeammateMarkAndTheStoredDeathAnswerForAnActor() {
        #expect(!adapter.isPlayerTeammate(Self.key))
        #expect(!adapter.isDead(Self.key))
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.playerTeammate: true]
        )
        host.fakeScripts.bridge = bridge
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.isPlayerTeammate(Self.key))
        #expect(adapter.isDead(Self.key))
    }

    @Test func aSaleReachesTheScriptsOfTheItem() {
        adapter.noteItemSold(Self.item)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.referenceKeyResult = Self.key
        host.fakeScripts.bridge = bridge
        adapter.noteItemSold(Self.item)
        #expect(bridge.queueItemSoldCalls.map(\.base) == [Self.key])
        #expect(bridge.queueItemSoldCalls.map(\.seller) == [.player])
    }

    @Test func aFightAnswersForAnActor() {
        #expect(!adapter.isFighting(Self.key))
        host.fakeActorWorld.isInCombatResult = true
        #expect(adapter.isFighting(Self.key))
    }

    @Test func thePackageSaysWhetherWeaponsStayOut() {
        #expect(!adapter.leavesWeaponsOut(Self.key))
        host.fakePackages.leavesWeaponsOutResult = true
        #expect(adapter.leavesWeaponsOut(Self.key))
        #expect(host.fakePackages.leavesWeaponsOutCalls == [Self.key, Self.key])
    }

    @Test func readoutsForwardToTheirPorts() {
        host.fakePlayer.isSneaking = true
        host.fakeStreamer.residents.appearanceSkipReasonsResult = ["no skeleton"]
        host.fakeCrime.theftBountyResult = 40
        host.fakeMagic.weaponEnchantments.enchantmentLineResult = "Fire Damage"
        host.fakeProgression.shownSkillNameResult = "Leichte Rüstung"
        #expect(adapter.skillName(at: 12) == "Leichte Rüstung")
        #expect(host.fakeProgression.shownSkillNameCalls == [12])
        #expect(adapter.isPlayerSneaking)
        #expect(adapter.appearanceSkipReasons(forActor: Self.item) == ["no skeleton"])
        #expect(adapter.theftBounty(of: Self.item, from: Self.key) == 40)
        #expect(adapter.enchantmentLine(of: Self.item, on: Self.key) == "Fire Damage")
        #expect(host.fakeActorWorld.actorValueHolderCalls == [Self.key])
        #expect(host.fakeMagic.weaponEnchantments.enchantmentLineCalls.map(\.item) == [Self.item])
    }

    /// A faction gives its name, the player the character's own, and a faction without a
    /// name an empty one.
    @Test func aShowOwnerContainerNamesItsOwner() throws {
        let faction = ESMFixture.record(
            "FACT", formID: 0x600,
            data: ESMFixture.field("FULL", ESMFixture.zstring("Companions"))
        )
        let file = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("FACT", contents: faction)
        )
        let records = FakeWorldRecords()
        records.factionStore = FactionStore(plugins: [("Skyrim.esm", file)])
        host.worldRecords = records
        let runtime = FakeWorldItemRuntimePort()
        host.fakeInventory.runtime = runtime
        let chest = InventoryAdapterFixture.interaction(.search)
        #expect(adapter.shownOwner(of: chest) == nil)

        let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x600)
        runtime.shownOwnerResult = .faction(key, requiredRank: 0)
        #expect(adapter.shownOwner(of: chest)?.isEmpty == true)
        host.fakeMapWorld.textValueKindResult = "Companions"
        #expect(adapter.shownOwner(of: chest) == "Companions")
        #expect(host.fakeMapWorld.textValueKindCalls.last?.value == .inline("Companions"))

        runtime.shownOwnerResult = .actor(.plugin(name: "skyrim.esm", objectID: 7))
        host.fakeActorWorld.displayNameResult = "Prisoner"
        #expect(adapter.shownOwner(of: chest) == "Prisoner")
        host.fakeWorldState.componentResult = PlayerIdentityState(
            race: FormID(0x13746), isFemale: false, name: "Hrolf"
        )
        #expect(adapter.shownOwner(of: chest) == "Hrolf")
    }

    @Test func searchingADeadActorOpensTheContainerMenuOnIt() throws {
        var corpse = InventoryAdapterFixture.interaction(.search)
        #expect(!adapter.interactions.searchCorpse(corpse))
        corpse.isCorpse = true
        #expect(adapter.interactions.searchCorpse(corpse))
        #expect(host.fakeContainerMenu.openCallCount == 0)
        let entry = try InventoryAdapterFixture.referenceEntry()
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeRagdoll.searchCorpseResult = true
        #expect(adapter.interactions.searchCorpse(corpse))
        #expect(host.fakeRagdoll.searchCorpseCalls == [entry.key])
        #expect(host.fakeContainerMenu.openCallCount == 1)
    }

    @Test func searchingAChestOpensTheContainerMenuAfterTheItemActions() {
        adapter.interactions.use(InventoryAdapterFixture.interaction(.search))
        #expect(host.fakeContainerMenu.openCallCount == 1)
        adapter.interactions.use(InventoryAdapterFixture.interaction(.take))
        #expect(host.fakeContainerMenu.openCallCount == 1)
    }

    @Test func onlyAFreeChairSeatsThePlayer() throws {
        let chair = InventoryAdapterFixture.interaction(
            .activate, seats: [InventoryAdapterFixture.seat()]
        )
        #expect(!adapter.interactions.useFurniture(InventoryAdapterFixture.interaction(.activate)))
        #expect(!adapter.interactions.useFurniture(chair))
        host.fakeStreamer.referenceEntryFormIDResult = try InventoryAdapterFixture.referenceEntry()
        host.fakeFurniture.useResult = .failure(.disabled)
        #expect(!adapter.interactions.useFurniture(chair))
        host.fakeFurniture.useResult = .failure(.noFreeSeat)
        #expect(adapter.interactions.useFurniture(chair))
        #expect(host.fakeFurniture.useCalls.map(\.actor) == [.player, .player])
    }

    @Test func theSessionBuilderReadsTheSameHost() {
        #expect(adapter.sessions.game === host)
    }

    @Test func anInmateIsAskedToServeTheSentence() {
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<MessageBoxText>()
        host.fakeCrime.crimeTextsValue = CrimeTexts()
        adapter.interactions.askToServeSentence()
        let call = host.fakeMessages.presentChoicesCalls.first
        #expect(call?.text == CrimeTexts().serveSentenceQuestion)
        #expect(call?.buttons.count == 2)
    }

    @Test func aCatchIsKeptInTheScriptedState() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        bridge.scriptedStateResult = ScriptedReferenceState(
            values: [ScriptedStateName.pickpocketCaughtDay: 3]
        )
        #expect(adapter.pickpocketCaughtDay(of: Self.key) == 3)
        adapter.notePickpocketCatch(on: 4, chargedTo: .player, by: Self.key)
        adapter.forgetPickpocketCatch(of: Self.key)
        #expect(bridge.updateScriptedStateCalls == [Self.key, Self.key])
    }

    @Test func settlingACatchUnlinksEachCatchOfThatFaction() {
        let bridge = FakePapyrusWorldStateBridgePort()
        let faction = ReferenceKey.generated(7)
        host.fakeScripts.bridge = bridge
        host.fakeWorldState.sortedDirtyKeysResult = [Self.key, .player]
        host.fakeWorldState.componentResult = ScriptedReferenceState(
            forms: [ScriptedStateName.pickpocketCaughtFaction: faction]
        )
        adapter.settlePickpocketCatches(chargedTo: faction, forgotten: false)
        adapter.settlePickpocketCatches(chargedTo: faction, forgotten: true)
        adapter.settlePickpocketCatches(chargedTo: .player, forgotten: true)
        #expect(bridge.updateScriptedStateCalls == [Self.key, .player, Self.key, .player])
    }

    @Test func aPlacedPoisonIsAppliedByThePlayer() {
        #expect(!adapter.applyPlacedPoison(Self.item, on: Self.key))
        host.fakeMagic.weaponEnchantments.applyPlacedPoisonResult = 1
        #expect(adapter.applyPlacedPoison(Self.item, on: Self.key))
        #expect(host.fakeMagic.weaponEnchantments.applyPlacedPoisonCalls.map(\.caster) == [
            .player,
            .player
        ])
    }

    @Test func perksModifyValuesAndLabels() throws {
        host.fakePerks.modifiedValueAtOnGivenResult = 1.5
        let subjects = PerkEvaluationSubjects(owner: .player)
        #expect(adapter.perkModified(
            1, at: .modBuyPrices, on: .player, given: (subjects, ConditionContext())
        ) == 1.5)
        #expect(adapter.temperingFactor(for: Self.item) == 1.5)
        #expect(host.fakePerks.modifiedValueAtOnGivenCalls.map(\.entryPoint)
            == [.modBuyPrices, .modTemperingHealth])
        #expect(adapter.perkActivateLabel(for: Self.item) == nil)
        host.fakeStreamer.referenceEntryFormIDResult = try InventoryAdapterFixture.referenceEntry()
        #expect(adapter.perkActivateLabel(for: Self.item) == nil)
        #expect(host.fakePerks.choicesCalls.map(\.entryPoint) == [.setActivateLabel])
    }

    @Test func aTargetTakesTheRuntimeLabel() {
        let labelled = InventoryAdapterFixture.interaction(.harvest)
        host.fakeInventory.craftingBench.labelledResult = labelled
        #expect(adapter.perks.labelled(nil) == nil)
        let target = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.take))
        #expect(adapter.perks.labelled(target)?.interaction == labelled)
    }

    @Test func emptyConditionsNeverFail() {
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        #expect(adapter.failingFunction(
            in: ConditionList(), sourcePlugin: "Skyrim.esm", temperingEnchanted: true
        ) == nil)
        #expect(adapter.failingVendorCondition(
            ConditionList(), sourcePlugin: "Skyrim.esm", merchant: Self.key
        ) == nil)
        #expect(host.fakeRuntimeState.conditionContextCalls.count == 2)
    }

    /// An item's pickup or putdown sound plays at the item, even while menus pause sound.
    @Test func anItemSoundIsForcedAtItsPosition() {
        let director = FakeWorldAudioSoundDirectorPort()
        host.fakeAudio.soundDirector = director
        adapter.playItemSound(FormID(0x51), at: SIMD3(1, 2, 3))
        #expect(director.forcePlaySoundCalls.map(\.formID) == [FormID(0x51)])
    }

    @Test func theUseKeyOnWorldItemsRegistersOnce() {
        let interactions = FrameSchedule<InteractionStep, InteractionEvent>()
        InventoryInteractions.WorldItems.registerInventoryWorldItems(
            adapter.interactions, on: interactions
        )
        #expect(interactions.registeredPhases == [.worldItems])
    }

    @Test func aCopysQuestNameComesFromTheMessages() {
        host.fakeMessageWorld.textResult = "Old Cup"
        let text = ItemQuestText(message: FormID(0x50), quest: FormID(0x90), run: 2)
        #expect(adapter.questName(text, baseName: "Cup") == "Old Cup")
        #expect(host.fakeMessageWorld.textCalls.map(\.baseName) == ["Cup"])
        #expect(host.fakeMessageWorld.textCalls.map(\.name.quest) == [FormID(0x90)])
    }
}

extension InventoryWorldAdapterTests {
    @Test func theCrosshairAndBooksComeFromTheHUDAndTheBookMenu() throws {
        let book = try #require(host.fakeMenuScreens.book as? FakeBookMenuPort)
        let target = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.take))
        host.fakeHUD.interactionTarget = target
        book.isBookResult = true
        #expect(adapter.crosshairInteraction == target.interaction)
        #expect(adapter.isBook(Self.item))
        #expect(adapter.shownOwner(of: InventoryAdapterFixture.interaction(.search)) == nil)
        #expect(adapter.shownOwner(of: target.interaction) == nil)
        #expect(adapter.questDisplayName(of: target.interaction) == nil)
        host.fakeStreamer.referenceEntryFormIDResult = try InventoryAdapterFixture.referenceEntry()
        host.fakeActorWorld.questDisplayNameResult = "Krev's Sword"
        #expect(adapter.questDisplayName(of: target.interaction) == "Krev's Sword")
        let names = host.fakeActorWorld.questDisplayNameCalls.map(\.baseName)
        #expect(names == [target.interaction.name])
        let entry = try InventoryAdapterFixture.referenceEntry()
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        let placed = try #require(entry.placedReference)
        #expect(adapter.interactions.glideStart(of: target.interaction.reference)
            == .placed(rotation: placed.placement.rotation, scale: placed.scale))
        host.fakeStreamer.referenceEntryFormIDResult = nil
        #expect(adapter.interactions.glideStart(of: target.interaction.reference)
            == .unplaced)
        #expect(!adapter.interactions.openBook(target.interaction))
        book.isBookResult = false
        #expect(!adapter.interactions.openBook(target.interaction))
        #expect(book.openCalls.isEmpty)
    }
}

extension InventoryWorldAdapterTests {
    /// The use key picks a spell tome up; a tome that cannot be taken does nothing.
    @Test func aSpellTomeInTheWorldIsNotRead() throws {
        let book = try #require(host.fakeMenuScreens.book as? FakeBookMenuPort)
        book.isBookResult = true
        let tome = InventoryAdapterFixture.interaction(.take)
        for (flags, isHandled) in [(UInt8(0x04), false), (UInt8(0x06), true)] {
            let record = ESMFixture.record(
                "BOOK", formID: InventoryAdapterFixture.baseID,
                data: ESMFixture.field("EDID", ESMFixture.zstring("Tome"))
                    + ESMFixture.field("DATA", InventoryFixture.bookData(
                        flags: flags, kind: 0, teaches: 0x600, value: 50
                    ))
            )
            let runtime = FakeWorldItemRuntimePort()
            runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(
                from: ActiveEffectFixture.plugin(records: [record])
            )
            host.fakeInventory.runtime = runtime
            #expect(adapter.interactions.openBook(tome) == isHandled)
        }
        #expect(book.openCalls.isEmpty)
    }
}

extension InventoryWorldAdapterTests {
    @Test func theMagicSideAnswersForASecondWornEnchantment() {
        #expect(!adapter.refusesWornEnchantment(of: FormID(0x30), on: .player))
        let enchantments = FakeMagicWeaponEnchantmentsPort()
        enchantments.refusesWornEnchantmentResult = true
        host.fakeMagic.weaponEnchantments = enchantments
        #expect(adapter.refusesWornEnchantment(of: FormID(0x30), on: .player))
    }
}

// MARK: - Scripted items

extension InventoryWorldAdapterTests {
    @Test func theStepForScriptedItemsReachesTheInventory() {
        host.fakeInventory.scriptItems.scriptAddScriptsResult = true
        #expect(adapter.addScriptsToItems(of: Self.key))
        #expect(host.fakeInventory.scriptItems.scriptAddScriptsCalls == [Self.key])
    }

    @Test func anActorHadABodyWhenItsStateSaysSo() {
        #expect(!adapter.hadBody(Self.key))
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        bridge.scriptedStateResult = ScriptedReferenceState()
        #expect(!adapter.hadBody(Self.key))
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.hadBody: true]
        )
        #expect(adapter.hadBody(Self.key))
    }

    /// An item is scripted when its record names a script.
    @Test func theRecordsSayWhichItemsAreScripted() throws {
        let script = ESMFixture.field("VMAD", VMADFixture.payload(
            scripts: [.init("BookScript", properties: [])]
        ))
        let file = try ESMFile(data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
            "MISC", contents: ESMFixture.record("MISC", formID: 0x101, data: script)
                + ESMFixture.record("MISC", formID: 0x102, data: Data())
        ))
        let isScripted = InventorySessionBuilder.scriptedItems(of: host.fakeStreamer)
        #expect(!isScripted(FormID(0x101)), "no records are loaded")
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)])
        )
        #expect(isScripted(FormID(0x101)))
        #expect(isScripted(FormID(0x101)), "a second question reads the kept answer")
        #expect(!isScripted(FormID(0x102)))
    }
}
