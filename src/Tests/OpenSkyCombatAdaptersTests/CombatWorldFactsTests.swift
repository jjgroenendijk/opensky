// The combat world reads actors, factions, perks, and gear through its ports.

import OpenSkyActorsInterface
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CombatWorldFactsTests {
    private let host = CombatHost()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let foeSeen = CombatActorObservation(key: foe, feet: SIMD3(100, 0, 0))

    /// Without a script bridge no `DEST` stage can hold the actor, so the hit stands.
    /// Without combat records no behaviour project loads, so no attack events are known.
    @Test func withoutRecordsAnActorHasNoAttackEvents() {
        #expect(adapter.attackEvents(of: Self.foe, right: .sword, left: .handToHand) == nil)
    }

    @Test func theRacesOfAProjectShareTheirEquipmentFlags() {
        var shared = SharedEquipmentFlags()
        #expect(shared.flags(ofProject: "defaultmale", race: 0x1FFF) == 0x1FFF)
        #expect(shared.flags(ofProject: "defaultmale", race: 0x0FFF) == 0x1FFF)
        #expect(shared.flags(ofProject: "defaultfemale", race: 0x0FFF) == 0x0FFF)
        #expect(shared.flags(ofProject: "wolfproject", race: nil) == nil)
        #expect(shared.flags(ofProject: "wolfproject", race: 1) == nil)
    }

    @Test func aHealthHitLandsWithoutAScriptBridge() {
        let runtime = FakeActorValueRuntimePort()
        runtime.damageKindByOnResult = ActorValueState(current: ActorValues(repeating: 50))
        host.fakeActorValues.runtime = runtime
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.foe,
            subject: .player
        )
        #expect(adapter.damageHealth(by: 5, of: Self.foe))
        #expect(runtime.restoreKindByOnCalls.isEmpty)
    }

    /// A scale that a script or a save set wins, and one that makes no sense counts as 1.
    @Test func aReferencesScaleComesFromItsMovedPlace() {
        #expect(adapter.referenceScale(of: Self.foe) == 1)
        for (scale, wanted) in [(Float(1.5), Float(1.5)), (0, 1), (.nan, 1)] {
            host.fakeWorldState.componentResult = ReferenceTransformOverride(
                position: .zero, rotation: .zero, scale: scale
            )
            #expect(adapter.referenceScale(of: Self.foe) == wanted)
        }
    }

    /// A race that cannot draw in the water refuses the player's draw only during a swim.
    @Test func onlyASwimmingPlayerRefusesADraw() {
        let runtime = FakeActorValueRuntimePort()
        var baseline = ActorValueBaseline(
            maximums: ActorValues(repeating: 100), regenPercentPerSecond: ActorValues(repeating: 0)
        )
        baseline.drawsInWater = false
        baseline.unarmedReach = 96
        runtime.baselineResult = baseline
        host.fakeActorValues.runtime = runtime
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        session.walkController.capsule = Self.foeSeen.capsule
        host.gameSession = session
        #expect(adapter.playerAttacker?.refusesDraw == false)
        session.walkController.isSwimming = true
        #expect(adapter.playerAttacker?.refusesDraw == true)
        #expect(adapter.playerAttacker?.unarmedReach == 96)
    }

    /// With no faction runtime nobody belongs to a faction, so a placed rune spares nobody.
    @Test func withoutAFactionRuntimeNobodyIsAMember() {
        #expect(!adapter.isMember(Self.foe, of: .plugin(name: "base.esm", objectID: 0x30)))
    }

    @Test func withoutARaceBareHandsUseTheDefaultImpacts() {
        #expect(adapter.unarmedImpactDataSet(of: Self.foe) == nil)
    }

    @Test func residentActorsComeFromTheActorWorld() {
        host.fakeActorWorld.combatActorsResult = [Self.foeSeen]
        host.fakeActorWorld.combatActorResult = Self.foeSeen
        #expect(adapter.residentActors().map(\.key) == [Self.foe])
        #expect(adapter.residentActor(key: Self.foe)?.key == Self.foe)
        #expect(host.fakeActorWorld.combatActorCalls == [Self.foe])
        #expect(adapter.selectedActor() == nil)
    }

    @Test func hostilityAndReactionGoThroughTheFactions() {
        host.fakeFactions.hostilityResult = .hostile
        host.fakeFactions.setHostilityResult = true
        #expect(adapter.hostility(of: Self.foe) == .hostile)
        #expect(adapter.setHostility(.neutral, on: Self.foe))
        #expect(host.fakeFactions.setHostilityCalls.map(\.key) == [Self.foe])
        #expect(adapter.reaction(of: Self.foe, toward: .player) == nil)
        #expect(host.fakeFactions.reactionCalls.map(\.observer) == [Self.foe])
        host.fakeFactions.isHostileResult = true
        #expect(adapter.isHostile(Self.foe, toward: .player))
        #expect(host.fakeFactions.isHostileCalls.map(\.observer) == [Self.foe])
    }

    @Test func aScriptCanMakeAnActorIgnoreFriendlyHits() {
        #expect(!adapter.ignoresFriendlyHits(Self.foe))
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.ignoreFriendlyHits: true]
        )
        host.fakeScripts.bridge = bridge
        #expect(adapter.ignoresFriendlyHits(Self.foe))
        #expect(!adapter.isPlayerTeammate(Self.foe))
    }

    @Test func theHelpFactsGoThroughTheScriptsAndTheCrimeState() {
        #expect(!adapter.isPlayerTeammate(Self.foe))
        host.fakeCrime.assistStandingResult = .clean
        #expect(adapter.crimeStanding(of: .player, judgedBy: Self.foe) == .clean)
        host.fakeCrime.assistStandingResult = .criminal
        #expect(adapter.crimeStanding(of: .player, judgedBy: Self.foe) == .criminal)
        host.fakeCrime.assistStandingResult = .criminalWhileAGuardFights
        #expect(
            adapter.crimeStanding(of: .player, judgedBy: Self.foe) == .criminalWhileAGuardFights
        )
        host.fakeCrime.isGuardResult = true
        host.fakeCrime.attacksPlayerOnSightForCrimesResult = true
        #expect(adapter.isGuard(Self.foe))
        #expect(adapter.attacksPlayerOnSightForCrimes(Self.foe))
        #expect(host.fakeCrime.isGuardCalls == [Self.foe])
    }

    @Test func withoutRuntimesTheActorFactsAreEmpty() {
        #expect(adapter.awareness(of: Self.foe, toward: .player).state == .unaware)
        #expect(adapter.actorValues(of: Self.foe) == nil)
        #expect(adapter.health(of: Self.foe) == nil)
        #expect(!adapter.damageHealth(by: 5, of: Self.foe))
        adapter.damageStamina(by: 5, of: Self.foe)
        adapter.payAttackStamina(5, of: Self.foe)
        adapter.pauseBowZoomStamina()
        #expect(adapter.level(of: Self.foe) == nil)
        #expect(!adapter.ownsPerk(editorID: "Juggernaut", on: .player))
        #expect(!adapter.ownsPerkEntry(at: .modSneakAttackMult, on: .player))
        #expect(adapter.combatStyle(of: Self.foe) == nil)
        #expect(adapter.actorName(of: Self.foe) == nil)
        #expect(adapter.playerAttacker == nil)
        #expect(adapter.playerShooter == nil)
        #expect(!adapter.isInInterior)
    }

    @Test func withoutAMagicRuntimeNoDiseaseIsFoundOrGiven() {
        #expect(adapter.attackDisease(of: Self.foe, event: "attackStart") == nil)
        #expect(!adapter.contractDisease(Self.foe, on: .player))
        #expect(host.fakeMessages.postWorldNoticeCalls.isEmpty)
    }

    @Test func raceAttacksComeFromTheMenuWorld() {
        host.fakeMenuWorld.attacksResult = [RaceAttack(properties: nil, event: "attackStart")]
        #expect(adapter.attacks(of: Self.foe).map(\.event) == ["attackStart"])
        #expect(host.fakeMenuWorld.attacksCalls == [Self.foe])
    }

    @Test func perkValuesComeFromThePerkPort() {
        host.fakePerks.multiplierResult = 1.5
        #expect(adapter.perks.perkMultiplier(at: .modAttackDamage, on: .player) == 1.5)
        #expect(host.fakePerks.multiplierCalls.count == 1)
    }

    @Test func gearReadsTheMagicAndInventoryPorts() {
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        host.fakeMagic.itemUse.hasReadiedSpellResult = true
        _ = adapter.gearReads.magicInfluence(of: Self.foe)
        #expect(host.fakeMagic.archetypeActions.influenceCalls == [Self.foe])
        #expect(adapter.gearReads.hasReadiedSpell(in: .left))
        #expect(adapter.gearReads.enchantmentProfile(of: FormID(0x500)) == nil)
        #expect(adapter.gearReads.equipment == nil)
        #expect(adapter.gearReads.temperLevel(of: FormID(0x500)) == 0)
        #expect(adapter.gearReads.equippedItems(of: .player).isEmpty)
        #expect(adapter.gearReads.leftHand(of: Self.foe) == nil)
        #expect(adapter.gearReads.playerCarriedItems().isEmpty)
        #expect(adapter.gearReads.carriedItems(of: Self.foe).isEmpty)
        #expect(adapter.movement.cellLocation(of: Self.foe) == nil)
        #expect(!adapter.gearReads.addItem(FormID(0x500), count: 1, to: Self.foe))
        #expect(!adapter.gearReads.hold(CombatHeldSet(right: FormID(0x500)), on: Self.foe))
        #expect(adapter.gearReads.itemCount(FormID(0x500), of: Self.foe) == 0)
        #expect(adapter.gearReads.weaponRule(of: Self.foe) == .any)
        #expect(!adapter.gearReads.removeOneFromPlayer(FormID(0x500)))
        #expect(!adapter.gearReads.removeOne(FormID(0x500), from: Self.foe))
    }

    @Test func anAttackBreaksConcealmentThroughTheMagicPort() {
        adapter.gearReads.breakConcealment(of: Self.foe)
        #expect(host.fakeMagic.archetypeActions.breakConcealmentCalls == [Self.foe])
    }

    @Test func aWeaponPaysItsEnchantmentThroughTheMagicPort() {
        let profile = ItemEnchantmentProfile(
            item: FormID(0x800), enchantment: .plugin(name: "base.esm", objectID: 0x801),
            parts: [], name: "Fiery Sword",
            castingType: .fireAndForget, delivery: .touch, type: .enchantment,
            capacity: 100, costPerUse: 10, wornRestriction: nil
        )
        host.fakeMagic.weaponEnchantments.payWeaponEnchantmentResult = true
        #expect(adapter.reporter.payWeaponEnchantment(profile, by: Self.foe))
        #expect(host.fakeMagic.weaponEnchantments.payWeaponEnchantmentCalls.map(\.attacker)
            == [Self.foe])
    }

    /// Only a `SPIT` type Disease spell is a disease.
    @Test func onlyADiseaseSpellIsADisease() throws {
        let records = [(UInt32(0x900), UInt32(1)), (0x901, 0)].map { formID, type in
            ESMFixture.record("SPEL", formID: formID, data: SpellStoreFixture.spellFields(
                editorID: "Spell\(formID)", name: "Ataxia",
                spit: SpellFixture.spit(type: type), effects: []
            ))
        }
        let spellbook = FakeSpellbookRuntimePort()
        spellbook.spellsValue = try SpellStore(
            plugins: [("base.esm", SpellStoreFixture.plugin(records: records))]
        )
        let caster = FakeCasterRuntimePort()
        caster.spellbook = spellbook
        #expect(adapter.spellCasts.disease(FormID(0x900)) == nil)
        host.fakeMagic.caster = caster
        #expect(adapter.spellCasts.disease(FormID(0x900))
            == .plugin(name: "base.esm", objectID: 0x900))
        #expect(adapter.spellCasts.disease(FormID(0x901)) == nil)
        #expect(adapter.spellCasts.disease(FormID(0x902)) == nil)
    }

    @Test func spellCastsNeedACasterRuntime() {
        let magic: any CombatMagicPort = adapter.magic
        #expect(magic.caster(of: Self.foe) == nil)
        #expect(magic.readiedSpell(in: .left, of: Self.foe) == nil)
        #expect(!magic.shout(Self.foe, by: Self.foe))
        #expect(!magic.begin(in: .right, dual: false, by: Self.foe))
        magic.stop(in: .right, by: Self.foe)
    }

    /// Without race records there is no animation project, so no travel and no size.
    @Test func withoutRecordsAnAttackHasNoTravelAndNoSize() {
        #expect(adapter.attackTravel(of: Self.foe, right: .sword, left: .handToHand) == 0)
        #expect(adapter.attackClips(of: Self.foe, right: .sword, left: .handToHand) == nil)
        #expect(adapter.flatHalfSize(of: Self.foe) == nil)
    }
}
