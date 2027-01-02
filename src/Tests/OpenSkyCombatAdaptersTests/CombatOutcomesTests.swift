// The combat world runs the coordinator's commands and shows kills and blood.

import Foundation
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import Testing

@MainActor
struct CombatOutcomesTests {
    private let host = CombatHost()
    private let idles = FakeIdlePort.standing()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let meleeHit = CombatHitRecord(damage: 12, kind: .melee, attacker: foe)

    init() {
        host.fakeIdleWorld.idles = idles
    }

    @Test func commandsReachTheirPorts() {
        let perception = FakePerceptionRuntimePort()
        perception.settings = .synthetic
        host.fakePerception.runtime = perception
        adapter.run([
            .showNotification("You are being attacked"),
            .showSoundNotification("Critical Strike on Bandit", sound: "UISneakAttack"),
            .removeReference(Self.foe),
            .resetRagdolls,
            .setCombatMusic(active: true),
            .playerAttackedOutsideCombat(.swing),
            .detectionEvent(owner: .player, level: 3, at: .zero),
            .detectionEvent(owner: Self.foe, level: nil, at: .zero)
        ])
        // A record's level becomes its sound value; no level is the normal one.
        #expect(perception.noteSoundEventCalls.map(\.level) == [200, 50])
        #expect(perception.noteSoundEventCalls.map(\.owner) == [.player, Self.foe])
        #expect(host.fakeHud.showNotificationCalls == ["You are being attacked"])
        #expect(host.fakeHud.showNoticeCalls.map(\.sound) == ["UISneakAttack"])
        #expect(host.fakeWorldState.resetKeyCalls == [Self.foe])
        #expect(host.fakeStoryWorld.notePlayerActCalls.map(\.act) == [.swing])
    }

    @Test func aStatCommandCountsAndAWeaponUseJoinsTheFavourites() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        host.fakeWorldState.miscStatsValue = MiscStatsState()
        bridge.referenceKeyResult = Self.foe
        adapter.run([.incrementStat("Backstabs"), .playerUsedWeapon(FormID(0x139B9))])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == ["Backstabs"])
        let saved = host.fakeWorldState.setCalls.compactMap { $0.component as? MiscStatsState }
        #expect(saved.last?.recentUses[.weapon] == [Self.foe])
    }

    @Test func aMeleeHitOnThePlayerSplattersTheScreenAndBloodiesTheWeapon() {
        adapter.run([.drewBlood(Self.meleeHit, target: .player)])
        #expect(host.fakeEffects.splatterScreenDamageCalls == [12])
        #expect(host.fakeEffects.bloodyWeaponCalls == [Self.foe])
    }

    /// The weapon stays clean after a block, a bash, one point of damage, or with gore off.
    @Test func theWeaponsBloodHasItsOwnRule() {
        var blocked = Self.meleeHit
        blocked.wasBlocked = true
        var bash = Self.meleeHit
        bash.isBash = true
        let weak = CombatHitRecord(damage: 1, kind: .melee, attacker: Self.foe)
        for hit in [blocked, bash, weak] {
            adapter.run([.drewBlood(hit, target: .player)])
        }
        #expect(host.fakeEffects.bloodyWeaponCalls.isEmpty)
        #expect(host.fakeEffects.splatterScreenDamageCalls == [12, 1], "a block draws no blood")
        host.fakeEffects.hidesGore = true
        adapter.run([.drewBlood(Self.meleeHit, target: .player)])
        #expect(host.fakeEffects.bloodyWeaponCalls.isEmpty)
        #expect(host.fakeEffects.splatterScreenDamageCalls.count == 2)
    }

    /// `ACBS` "does not bleed" keeps the body clean, not the weapon.
    @Test func anActorThatDoesNotBleedStillMarksTheWeapon() {
        host.fakeMenuWorld.recordFlagsOfResult = .doesNotBleed
        adapter.run([.drewBlood(
            CombatHitRecord(damage: 12, kind: .melee, attacker: .player), target: Self.foe
        )])
        #expect(!adapter.bleeds(Self.foe, struckBy: .player))
        #expect(host.fakeEffects.bloodyWeaponCalls == [.player])
    }

    @Test func aRangedHitOnAnNPCDrawsNoWeaponBlood() {
        let arrow = CombatHitRecord(damage: 5, kind: .ranged, attacker: .player)
        adapter.run([.drewBlood(arrow, target: Self.foe)])
        #expect(host.fakeEffects.splatterScreenDamageCalls.isEmpty)
        #expect(host.fakeEffects.bloodyWeaponCalls.isEmpty)
    }

    @Test func anActorWithoutRaceRecordsBleeds() {
        #expect(adapter.bleeds(Self.foe, struckBy: .player))
        #expect(!adapter.actorFlies(Self.foe))
        #expect(!adapter.actorIsChild(Self.foe))
        #expect(adapter.impactMaterial(of: Self.foe) == nil)
    }

    @Test func aPlayerKillMoveStartsTheKillCam() {
        idles.startKillMoveResult = true
        let attempt = KillMoveAttempt(
            attacker: .player, target: Self.foe, action: KillMoveAttempt.attackAction, kills: true
        )
        #expect(adapter.startKillMove(attempt))
        #expect(host.fakeCinematicCamera.playKillCamCalls.count == 1)
        idles.startKillMoveResult = false
        #expect(!adapter.startKillMove(attempt))
        #expect(!adapter.isInKillMove(Self.foe))
    }

    /// The way into and out of a seat counts, a free seat does not.
    @Test func anActorOnItsWayIntoASeatUsesFurniture() {
        for (state, uses) in [
            (FurnitureUse.SitState.readyToSit, true), (.sitting, true), (.notSitting, false)
        ] {
            idles.furnitureResolution = FurnitureConditionResolution(uses: [
                Self.foe: FurnitureUse(
                    sitState: state, animationType: 0, entry: 0, furniture: nil
                )
            ])
            #expect(adapter.usesFurniture(Self.foe) == uses)
        }
        #expect(!adapter.usesFurniture(.player))
    }

    @Test func thePlayerAsVictimLeavesFirstPerson() {
        idles.startKillMoveResult = true
        let session = FakeGameSessionPort()
        session.movementMode = .walk
        host.gameSession = session
        let attempt = KillMoveAttempt(
            attacker: Self.foe, target: .player, action: KillMoveAttempt.attackAction, kills: true
        )
        #expect(adapter.startKillMove(attempt))
        #expect(session.setMovementModeCalls == [.thirdPerson])
        #expect(host.fakeCinematicCamera.playKillCamCalls.isEmpty)
    }

    @Test func aTargetCanBeKilledWhenZeroHealthMeansDeath() {
        host.fakeRagdollWorld.zeroHealthOutcomeResult = .dies
        #expect(adapter.canBeKilled(Self.foe, by: .player))
        #expect(host.fakeRagdollWorld.zeroHealthOutcomeCalls.map(\.key) == [Self.foe])
    }

    /// The player in first person hears `XNAM`, anyone else `SNAM`; each shot is an
    /// action sound at the weapon's `VNAM` level, and no detection event.
    @Test func aShotPlaysItsFireSoundAndIsAnActionSound() throws {
        let bow = FormID(0x300)
        var level = Data()
        level.appendUInt32(2)
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "WEAP", formID: bow.rawValue,
            data: ESMFixture.field("DATA", InventoryFixture.weaponData(
                value: 10, weight: 5, damage: 7
            )) + InventoryFixture.formIDField("SNAM", 0x51)
                + InventoryFixture.formIDField("XNAM", 0x52) + ESMFixture.field("VNAM", level)
        )])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        let director = FakeWorldAudioSoundDirectorPort()
        host.fakeAudio.soundDirector = director
        let perception = FakePerceptionRuntimePort()
        perception.settings = .synthetic
        host.fakePerception.runtime = perception
        adapter.run([
            .weaponFired(bow, by: .player, at: .zero, firstPerson: true),
            .weaponFired(bow, by: Self.foe, at: .zero, firstPerson: false),
            .weaponFired(FormID(0x399), by: Self.foe, at: .zero, firstPerson: false)
        ])
        #expect(director.playSoundCalls.map(\.formID) == [FormID(0x52), FormID(0x51)])
        #expect(perception.noteActionSoundCalls.map(\.owner) == [.player, Self.foe])
        #expect(perception.noteActionSoundCalls.map(\.level) == [10, 10])
        #expect(perception.noteSoundEventCalls.isEmpty)
    }

    @Test func thePlayerFeelsPainAndAnNPCSaysAHitLine() {
        let session = FakeGameSessionPort()
        session.imageSpaceValue = ImageSpaceState()
        host.gameSession = session
        adapter.run([
            .painReaction(PainReaction(actor: .player, cause: .hardLanding, settings: .vanilla)),
            .painReaction(PainReaction(actor: Self.foe, cause: .hostileEffect, settings: .vanilla)),
            .painReaction(PainReaction(actor: Self.foe, cause: .drowning, settings: .vanilla))
        ])
        #expect(host.fakeEffects.startTargetedModifierCalls.first?.strength == 1.5)
        #expect(host.fakeControllerRumble.painCalls.count == 1)
        #expect(host.fakeDialogue.combatLineCalls.map(\.speaker) == [Self.foe])
    }

    @Test func aHitOnThePlayerCentresGetHitOnTheAttackerUnlessBlocked() {
        let session = FakeGameSessionPort()
        session.imageSpaceValue = ImageSpaceState()
        host.gameSession = session
        adapter.run([
            .playerHit(attacker: Self.foe, strength: 1.5),
            .playerHit(attacker: nil, strength: 1.5),
            .playerStruck(blocked: false),
            .playerStruck(blocked: true)
        ])
        // The player's own blows rumble without a flash.
        let blocked = HitRumble(motor: .highFrequency, strength: 0.5, seconds: 0.3)
        #expect(host.fakeControllerRumble.weaponHitCalls == [
            HitRumble(motor: .lowFrequency, strength: 0.75, seconds: 0.3), blocked,
            HitRumble(motor: .lowFrequency, strength: 0.5, seconds: 0.3), blocked
        ])
        let targets = host.fakeEffects.startTargetedModifierCalls.map(\.target)
        #expect(targets == [ModifierTarget(actor: Self.foe), nil])
    }

    @Test func aDownedEssentialAndAReanimatedActorFeelNoPain() {
        #expect(!adapter.feelsNoPain(Self.foe))
        host.fakeRagdoll.isDownedEssentialResult = true
        #expect(adapter.feelsNoPain(Self.foe))
        host.fakeRagdoll.isDownedEssentialResult = false
        host.fakeMagic.commanded = [CommandedActor(
            actor: Self.foe, caster: .player, kind: .reanimated, holder: Self.foe, sequence: 1
        )]
        #expect(adapter.feelsNoPain(Self.foe) && !adapter.feelsNoPain(.player))
    }

    @Test func godModeSparesOnlyThePlayer() {
        let runtime = FakeActorValueRuntimePort()
        host.fakeActorValues.runtime = runtime
        #expect(adapter.takesDamage(.player))
        runtime.godMode = true
        #expect(!adapter.takesDamage(.player) && adapter.takesDamage(Self.foe))
    }

    @Test func aHitShaderKeyCentresGetHitOnItsReferenceAndFadesWithDistance() {
        let session = FakeGameSessionPort()
        session.imageSpaceValue = ImageSpaceState()
        host.gameSession = session
        host.fakeCombat.painSettingsValue = .vanilla
        adapter.startHitShader(on: Self.foe, distance: 0)
        adapter.startHitShader(on: Self.foe, distance: 6000)
        let calls = host.fakeEffects.startTargetedModifierCalls
        #expect(calls.map(\.strength) == [5])
        #expect(calls.map(\.target) == [ModifierTarget(actor: Self.foe)])
    }
}
