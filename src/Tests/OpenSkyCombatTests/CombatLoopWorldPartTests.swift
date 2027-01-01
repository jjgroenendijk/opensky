// The combat loop's world over a fake `CombatWorld`: each answer reads the world, a
// combat part, or the shared state, and each request reaches the world or the queue.

import Foundation
@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyRenderCore
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CombatLoopWorldPartTests {
    private static let foe = ReferenceKey.generated(7)
    private static let ally = ReferenceKey.generated(8)

    private static func coordinator(_ world: FakeCoordinatorWorld) -> CombatCoordinator {
        CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    @Test func theLoopSeesTheResidentActorsAndThePlayer() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(5, 0, 0))]
        let part = Self.coordinator(world).loopWorld
        #expect(part.combatActors().map(\.key) == [Self.foe])
        #expect(part.combatPlayer.key == .player)
        #expect(part.combatWeapon(of: Self.foe) == .unarmed)
        #expect(!part.combatInInterior)
        #expect(!part.combatFlies(Self.foe))
    }

    /// Two one-handed weapons fill both hands; a left-hand hold puts its item left.
    @Test func anNPCHoldsASecondOneHandedWeaponInItsLeftHand() throws {
        let world = FakeCoordinatorWorld()
        let records = [0x800, 0x801].map { id in
            var fields = ESMFixture.field("EDID", ESMFixture.zstring("Sword\(id)"))
            fields += ESMFixture.field(
                "DATA", InventoryFixture.weaponData(
                    value: 50,
                    weight: 7,
                    damage: id == 0x800 ? 7 : 5
                )
            )
            fields += ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                animation: 1, speed: 1, reach: 1, flags: 0
            ))
            return ESMFixture.record("WEAP", formID: UInt32(id), data: fields)
        }
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: records))
        let coordinator = CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
        world.equipped[Self.foe] = [
            (item: FormID(0x800), temperLevel: 0), (item: FormID(0x801), temperLevel: 0)
        ]
        #expect(coordinator.loopWorld.combatWeapon(of: Self.foe).damage == 7)
        #expect(coordinator.loopWorld.combatLeftWeapon(of: Self.foe)?.damage == 5)
        world.leftHands[Self.foe] = LeftHandHold(item: FormID(0x800))
        #expect(coordinator.loopWorld.combatWeapon(of: Self.foe).damage == 5)
        #expect(coordinator.loopWorld.combatLeftWeapon(of: Self.foe)?.damage == 7)
    }

    /// A coordinator whose items hold a hunting bow, `0x800`.
    private static func archerCoordinator(
        _ world: FakeCoordinatorWorld
    ) throws -> CombatCoordinator {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("HuntingBow"))
        fields += ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 50, weight: 7, damage: 7)
        )
        fields += ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
            animation: 7, speed: 1, reach: 1, flags: 0
        ))
        let bow = ESMFixture.record("WEAP", formID: 0x800, data: fields)
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: [bow]))
        return CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
    }

    /// An arrow already counted the Archery skill when it left the bow, so its hit adds only
    /// the armour of its target, with or without a bow in the shooter's hands.
    @Test func anNPCsArrowCountsTheArmourItHits() throws {
        let world = FakeCoordinatorWorld()
        let part = try Self.archerCoordinator(world).projectileWorld
        let archery = try #require(ActorValueIdentity.index(named: "Archery"))
        let resist = try #require(ActorValueIdentity.index(named: "Damage Resist"))
        world.values[Self.foe] = [archery: 50]
        #expect(part.applyProjectileDamage(10, to: .player, from: Self.foe))
        world.equipped[Self.foe] = [(item: FormID(0x800), temperLevel: 0)]
        #expect(part.applyProjectileDamage(10, to: .player, from: Self.foe))
        world.values[.player] = [resist: 100]
        #expect(part.applyProjectileDamage(10, to: .player, from: Self.foe))
        let amounts = world.damage.map(\.amount)
        #expect(amounts.prefix(2) == [10, 10])
        #expect(abs(amounts[2] - 10 * 0.88) < 0.001)
    }

    /// An NPC fights with its first equipped weapon; a bow makes it an archer.
    @Test func anNPCSwingsItsEquippedWeapon() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = try Self.archerCoordinator(world)
        world.equipped[Self.foe] = [
            (item: FormID(0x900), temperLevel: 0),
            (item: FormID(0x800), temperLevel: 0)
        ]
        let weapon = coordinator.loopWorld.combatWeapon(of: Self.foe)
        #expect(weapon.handType == .bow)
        #expect(weapon.damage == 7)
        #expect(coordinator.loopWorld.combatWeapon(of: Self.ally) == .unarmed)
        #expect(coordinator.loopWorld.fireCombatArrow(CombatArrowShot(
            shooter: CombatActorObservation(key: Self.foe, feet: .zero),
            target: MeleeTarget(key: .player, feet: SIMD3(500, 0, 0)),
            bow: weapon
        )) == false)
        #expect(world.carriedItems(of: Self.foe).isEmpty)
        #expect(!coordinator.loopWorld.holdCombatSet(
            CombatHeldSet(right: FormID(0x500)), on: Self.foe
        ))
        #expect(world.cellLocation(of: Self.foe) == nil)
    }

    @Test func aWorldWithoutRacesPassesNoDisease() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).loopWorld
        #expect(part.combatAttackDisease(of: Self.foe, event: "attackStart") == nil)
        #expect(part.combatDiseaseResist(of: Self.foe) == nil)
        #expect(!part.contractCombatDisease(Self.ally, on: Self.foe))
        #expect(part.unarmedImpactDataSet(of: Self.foe) == nil)
        #expect(part.combatAttackEvents(of: Self.foe, right: .sword, left: .handToHand) == nil)
    }

    @Test func aLoopBlowWithoutAnAttackerLandsOnTheWorld() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).loopWorld
        #expect(part.applyCombatDamage(12, to: Self.foe))
        #expect(world.damage.map(\.amount) == [12])
        #expect(world.damage.map(\.key) == [Self.foe])
    }

    @Test func theConfidenceNeedsTheSwitchAndAValue() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let part = coordinator.loopWorld
        #expect(part.combatConfidence(of: Self.foe) == nil)
        world.values[Self.foe] = [CombatLoopWorldPart.confidenceIndex: 2]
        #expect(part.combatConfidence(of: Self.foe) == 2)
        coordinator.shared.usesTemperament = false
        #expect(part.combatConfidence(of: Self.foe) == nil)
    }

    @Test func anActorWithoutAReactionNeverAssists() {
        let world = FakeCoordinatorWorld()
        world.values[Self.ally] = [CombatLoopWorldPart.assistanceIndex: 2]
        #expect(!Self.coordinator(world).loopWorld.combatAssists(Self.ally, ally: Self.foe))
    }

    @Test func theHelpFactsReadTheWorldAndTheMorality() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let part = coordinator.loopWorld
        #expect(!part.combatIsTeammate(Self.ally))
        #expect(!part.combatIgnoresFriendlyHits(Self.ally))
        #expect(part.combatCrimeStanding(of: Self.foe, judgedBy: Self.ally) == .clean)
        #expect(!part.combatIsGuard(Self.ally))
        #expect(!part.combatAttacksPlayerOnSightForCrimes(Self.ally))
        #expect(part.combatMorality(of: Self.ally) == 0)
        world.values[Self.ally] = [CombatLoopWorldPart.moralityIndex: 3]
        #expect(part.combatMorality(of: Self.ally) == 3)
        coordinator.shared.usesTemperament = false
        #expect(part.combatMorality(of: Self.ally) == 0)
    }

    @Test func anActorWithoutAReactionCountsAsNoFriendOfThePlayer() {
        let part = Self.coordinator(FakeCoordinatorWorld()).loopWorld
        #expect(part.combatReaction(toPlayerOf: Self.ally) == nil)
    }

    /// A world without factions gives two NPCs no reaction and no hostility.
    @Test func twoNPCsWithoutFactionsAreNoFoes() {
        let part = Self.coordinator(FakeCoordinatorWorld()).loopWorld
        #expect(part.combatReaction(of: Self.ally, toward: Self.foe) == nil)
        #expect(!part.combatIsHostile(Self.ally, toward: Self.foe))
    }

    @Test func theBlockAndItsTermsComeFromTheSharedParts() {
        let world = FakeCoordinatorWorld()
        world.perkFactors[.modPercentBlocked] = 0.5
        let part = Self.coordinator(world).loopWorld
        #expect(part.combatBlock(of: Self.foe) == nil)
        #expect(part.combatBlock(of: Self.foe, from: .player) == nil)
        #expect(!part.combatWearsShield(Self.foe))
        #expect(part.combatBlockPerks(0.4, of: Self.foe) == 0.2)
        #expect(part.combatBlocker(of: Self.foe) == MeleeBlocker())
        for (name, value) in [("Block", Float(40)), ("Shield Perks", 0.5)] {
            let index = ActorValueIdentity.index(named: name) ?? -1
            world.values[Self.foe, default: [:]][index] = value
        }
        #expect(part.combatBlocker(of: Self.foe) == MeleeBlocker(skill: 40, shieldPerks: 0.5))
        let result = MeleeDamageResult(base: 10, blockedFraction: 0.5, applied: 5)
        part.applyCombatBlockStamina(result, stagger: 0, to: Self.foe)
        #expect(world.staminaDamage.map(\.key) == [Self.foe])
    }

    @Test func anNPCBlowIsAPlainStrikeWithoutPerkSpells() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).loopWorld
        let blow = CombatBlow(attacker: Self.foe, handType: .handToHand, baseDamage: 4)
        #expect(part.combatStrike(blow, on: .player).sneakMultiplier == 1)
        #expect(!part.combatSweeps(blow))
        world.perkAddends[.setSweepAttack] = 1
        #expect(part.combatSweeps(blow))
        world.perkAddends = [:]
        part.applyCombatHitSpell(blow, on: .player)
        part.applyCombatSwingSpell(blow, at: .player)
        #expect(world.spellHits.isEmpty)
    }

    @Test func theAwarenessIsWhatTheWorldDetects() {
        let world = FakeCoordinatorWorld()
        world.detects[Self.foe] = [.player]
        let part = Self.coordinator(world).loopWorld
        #expect(part.combatAwareness(of: Self.foe, toward: .player).isDetected)
        #expect(!part.combatAwareness(of: Self.ally, toward: .player).isDetected)
    }

    @Test func movesReachTheWorld() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).loopWorld
        #expect(part.moveCombatActor(Self.foe, to: SIMD3(1, 0, 0)))
        #expect(part.moveCombatActor(Self.foe, to: SIMD3(2, 0, 0), pace: .run))
        part.turnCombatActor(Self.foe, toward: .zero)
        let foe = CombatActorObservation(key: Self.foe, feet: .zero)
        part.turnCombatActor(foe, toward: SIMD3(10, 0, 0), as: .warning)
        part.turnCombatActor(foe, toward: .zero, as: .warning)
        part.lookCombatActor(Self.foe, at: .player, seconds: 5)
        #expect(world.looks[Self.foe]?.target == .player)
        #expect(world.looks[Self.foe]?.seconds == 5)
        part.stopCombatMovement(of: Self.foe)
        part.resumeCombatPackage(for: Self.foe)
        #expect(!part.playCombatClip(.stagger, on: Self.foe))
    }

    @Test func aPaceAndItsSpeedsGoThroughTheMover() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).loopWorld
        let pace = CombatPace(level: 0.75, brakesHard: true)
        #expect(part.repaceCombatActor(Self.foe, to: SIMD3(3, 0, 0), pace: pace))
        #expect(world.calls.repaced.map(\.key) == [Self.foe])
        #expect(world.calls.repaced.map(\.point) == [SIMD3(3, 0, 0)])
        #expect(world.calls.repaced.map(\.pace) == [pace])
        #expect(part.combatWalkRunSpeeds(of: Self.foe) == nil)
        world.calls.walkRunSpeeds[Self.foe] = CombatWalkRunSpeeds(walk: 80, run: 370)
        #expect(part.combatWalkRunSpeeds(of: Self.foe) == CombatWalkRunSpeeds(walk: 80, run: 370))
    }

    /// Motion without paths of its own walks straight there and knows no path end.
    @Test func aWalkWithinAToleranceReachesTheMover() {
        let part = Self.coordinator(FakeCoordinatorWorld()).loopWorld
        let point = SIMD3<Float>(3, 0, 0)
        let plain = part.moveCombatActor(Self.foe, to: point, pace: nil)
        #expect(part.moveCombatActor(Self.foe, to: point, pace: nil, within: 50) == plain)
        #expect(part.combatPathEnd(of: Self.foe, to: point) == nil)
        #expect(part.combatPathPoint(of: Self.foe) == nil)
        #expect(part.combatStandsOnNavmesh(Self.foe))
        #expect(part.combatActionEvent("ActionForceEquip", of: Self.foe) == nil)
    }

    @Test func anActorWithoutValuesIsUnaggressive() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).loopWorld
        #expect(part.combatAggression(of: Self.foe) == 0)
        world.values[Self.foe] = [CombatLoopWorldPart.aggressionIndex: 2]
        #expect(part.combatAggression(of: Self.foe) == 2)
    }

    @Test func clearingTransientsAndMusicQueueCommands() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        coordinator.loopWorld.despawnCombatTransients()
        coordinator.loopWorld.setCombatMusicActive(true)
        #expect(coordinator.takeCommands() == [.resetRagdolls, .setCombatMusic(active: true)])
    }
}

extension CombatLoopWorldPartTests {
    @Test func theInfluenceOfAnActorIsNoneWithoutEffects() {
        let part = Self.coordinator(FakeCoordinatorWorld()).loopWorld
        #expect(!part.combatInfluence(of: Self.foe).isEthereal)
    }
}

/// The calls every combat world shares: the reporter, the graphs, and the queue.
@MainActor
struct CombatSharedPartTests {
    private static let foe = ReferenceKey.generated(7)

    @Test func reportsAndHitsReachTheWorldReporter() {
        let world = FakeCoordinatorWorld()
        let part = CombatCoordinator(world: world, data: nil).meleeWorld
        let use = SkillUseEvent(actor: .player, action: .sneakAttack, amount: 3)
        #expect(part.reportSkillUse(use) == 3)
        #expect(world.skillUses == [use])
        _ = part.reportScriptHit(ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 3))
        let payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
            caster: .player,
            entries: [], isHostile: true, ignoresResistance: false, projectile: nil, name: "Flames"
        )
        part.applySpellHit(SpellHit(payload: payload, targets: [SpellHitTarget(key: Self.foe)]))
        #expect(world.spellHits.count == 1)
        part.spellLanded(payload, at: .zero)
        part.applyWeaponPoison(WeaponPoisonHit(attacker: .player, weapon: nil, target: Self.foe))
        #expect(part.applyWeaponEnhancement(attacker: .player, target: Self.foe) == 0)
        let profile = ItemEnchantmentProfile(
            item: FormID(0x800), enchantment: .plugin(name: "base.esm", objectID: 0x801),
            parts: [], name: "Fiery Sword",
            castingType: .fireAndForget, delivery: .touch, type: .enchantment,
            capacity: 100, costPerUse: 10, wornRestriction: nil
        )
        let hit = WeaponEnchantmentHit(profile: profile, attacker: .player, target: Self.foe)
        #expect(part.applyWeaponEnchantment(hit) == nil)
    }

    @Test func theReporterPaysForAWeaponEnchantment() {
        let world = FakeCoordinatorWorld()
        let part = CombatCoordinator(world: world, data: nil).meleeWorld
        let profile = ItemEnchantmentProfile(
            item: FormID(0x800), enchantment: .plugin(name: "base.esm", objectID: 0x801),
            parts: [], name: "Fiery Sword",
            castingType: .fireAndForget, delivery: .touch, type: .enchantment,
            capacity: 100, costPerUse: 10, wornRestriction: nil
        )
        #expect(!part.payWeaponEnchantment(profile, by: Self.foe))
        #expect(world.calls.enchantmentPayers == [Self.foe])
    }

    /// A swing is blocked by a wall or by the ground between the two bodies.
    @Test func aSwingNeedsAClearLineToItsTarget() {
        let world = FakeCoordinatorWorld()
        let part = CombatCoordinator(world: world, data: nil).meleeWorld
        #expect(part.meleeHasClearLine(to: MeleeTarget(key: Self.foe, feet: .zero)))
        #expect(world.sweeps.isEmpty)
        let target = MeleeTarget(key: Self.foe, feet: SIMD3(100, 0, 0))
        #expect(part.meleeHasClearLine(to: target))
        #expect(world.sweeps.count == 1)
        world.sweepHit = ShapeSweepHit(
            reference: FormID(0x0003_0000), distance: 40, position: SIMD3(40, 0, 64),
            normal: SIMD3(-1, 0, 0), startsOverlapping: false, material: nil
        )
        #expect(!part.meleeHasClearLine(to: target))
        world.sweepHit = nil
        world.groundHitResult = TerrainRayHit(
            position: SIMD3(50, 0, 64), normal: SIMD3(0, 0, 1), distance: 50
        )
        #expect(!part.meleeHasClearLine(to: target))
    }

    @Test func aCoordinatorWithoutDataHasNoArchery() {
        #expect(CombatCoordinator(world: FakeCoordinatorWorld(), data: nil).archery == nil)
    }

    @Test func thePlayerGraphTakesAnEventAndAVariableWithoutATarget() {
        let world = FakeCoordinatorWorld()
        let part = CombatCoordinator(world: world, data: nil).meleeWorld
        part.writeCombatVariable(.bool(true), named: "bIsBlocking")
        #expect(part.raiseCombatEvent("blockStart", on: .player))
        #expect(world.raisedEvents == ["blockStart"])
        #expect(part.impactMaterial(of: Self.foe) == nil)
    }

    @Test func thePlayersGraphAnswersForItsDrawAndItsRecoil() {
        let world = FakeCoordinatorWorld()
        let part = CombatCoordinator(world: world, data: nil).meleeWorld
        #expect(part.meleeDrawClip(after: CombatGraphNames.magicEquip) == .missing)
        #expect(part.meleeGraphTook(CombatGraphNames.recoilStart) == nil)
        world.writeActorGraphVariable(.bool(true), named: "IsUnequipping", on: .player)
        world.graphHandled = true
        #expect(part.meleeDrawClip(after: CombatGraphNames.unequip) == .playing)
        world.graphHandled = false
        #expect(part.meleeDrawClip(after: CombatGraphNames.unequip) == .refused)
        #expect(part.meleeGraphTook(CombatGraphNames.recoilStart) == false)
    }

    @Test func anNPCGraphIsWrittenAndReadThroughTheWorld() {
        let world = FakeCoordinatorWorld()
        let part = CombatCoordinator(world: world, data: nil).loopWorld
        #expect(part.combatGraphIsAttackReady(Self.foe) == nil)
        #expect(part
            .combatDrawClip(of: Self.foe, isSheathing: false, after: "WeapEquip") == .missing)
        part.writeCombatActorVariable(.bool(false), named: "IsAttackReady", on: Self.foe)
        part.writeCombatActorVariable(.bool(true), named: "IsEquipping", on: Self.foe)
        #expect(part.combatGraphIsAttackReady(Self.foe) == false)
        #expect(part
            .combatDrawClip(of: Self.foe, isSheathing: false, after: "WeapEquip") == .playing)
        world.graphHandled = true
        #expect(part
            .combatDrawClip(of: Self.foe, isSheathing: false, after: "WeapEquip") == .playing)
        part.writeCombatActorVariable(.bool(false), named: "IsEquipping", on: Self.foe)
        #expect(part
            .combatDrawClip(of: Self.foe, isSheathing: false, after: "WeapEquip") == .refused)
        part.writeCombatActorVariable(.bool(true), named: "IsEquipping", on: Self.foe)
        #expect(
            part.combatDrawClip(of: Self.foe, isSheathing: false, after: nil) == .refused,
            "no idle passed"
        )
        #expect(part.combatGraphTook("recoilStart", on: Self.foe) == true)
        #expect(!part.combatIsInKillMove(Self.foe))
        world.inKillMove = [Self.foe]
        #expect(part.combatIsInKillMove(Self.foe))
    }
}
