// The combat shell over a fake world: what it reads, what it forwards, and the
// state it keeps. The rules are tested in `CombatCoreTests`.

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CombatCoordinatorTests {
    private static let guardKey = ReferenceKey.generated(1)

    private static func coordinator(_ world: FakeCoordinatorWorld) -> CombatCoordinator {
        CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    @Test func theConfidenceAndAssistanceSwitchFollowsTheSavedSetting() {
        let coordinator = CombatCoordinator(world: FakeCoordinatorWorld(), data: nil)
        let store = PlayerSettingsStore(persistence: nil)
        coordinator.panels.load(settings: store)
        #expect(coordinator.panels.usesCombatTemperament)
        store.set(.combatTemperament, to: 0)
        coordinator.panels.load(settings: store)
        #expect(!coordinator.panels.usesCombatTemperament)
    }

    @Test func aCombatEventOnAnNPCReachesThatNPCsGraph() {
        let world = FakeCoordinatorWorld()
        let coordinator = CombatCoordinator(world: world, data: nil)
        let npc = ReferenceKey.generated(9)
        let magnitude = CombatGraphNames.staggerMagnitude
        coordinator.meleeWorld.writeCombatVariable(.real(0.5), named: magnitude, on: npc)
        #expect(coordinator.raiseCombatEvent(CombatGraphNames.staggerStart, on: npc))
        #expect(world.actorGraphEvents[npc] == [CombatGraphNames.staggerStart])
        #expect(world.actorGraphVariables[npc]?[magnitude] == .real(0.5))
        #expect(world.raisedEvents.isEmpty)
    }

    @Test func aCoordinatorWithoutGameDataReportsItselfUnavailable() {
        let coordinator = CombatCoordinator(world: FakeCoordinatorWorld(), data: nil)
        #expect(coordinator.meleeCombatSnapshot == .unavailable)
        #expect(coordinator.combatLoopSnapshot == .unavailable)
        #expect(coordinator.projectileReadout == ProjectileReadout())
        #expect(coordinator.panels.requestMeleeAttack()
            .text == "Melee unavailable: no game data loaded.")
        #expect(coordinator.panels.spawnDevProjectile()
            .text == "Archery unavailable: no game data loaded.")
        #expect(coordinator.playerActionFacts == nil)
    }

    @Test func anIdlePlayerReadsNoAttackState() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        coordinator.clearPlayerAttackState()
        #expect(coordinator.playerActionFacts?.attackState == ActorAttackState.none)
    }

    @Test func theLoopReadsTheStyleTheWorldResolves() {
        let world = FakeCoordinatorWorld()
        let style = CombatStyleTuning(
            offensiveMultiplier: 1, defensiveMultiplier: 0.5, meleeScoreMultiplier: 1,
            magicScoreMultiplier: 1, name: "csTestBrute"
        )
        world.styles[Self.guardKey] = style
        let coordinator = Self.coordinator(world)
        #expect(coordinator.loopWorld.combatStyle(of: Self.guardKey) == style)
        #expect(coordinator.loopWorld.combatStyle(of: .player) == nil)
        #expect(!coordinator.loopWorld.combatUsesFurniture(Self.guardKey), "a world without seats")
        let loop = coordinator.shared.loop
        let inputs = CombatBehaviorInputs(
            actorPosition: SIMD3(100, 0, 0), targetPosition: .zero
        )
        _ = loop.map {
            CombatLoopRuntime.FightSteps(owner: $0).stepBehavior(of: Self.guardKey, inputs: inputs)
        }
        let moves = coordinator.assistReadout.closeMoves
        #expect(moves.map(\.actor) == [Self.guardKey])
        #expect(moves.first?.current == nil)
        let other = loop?.refuseCloseMove(of: Self.guardKey)
        #expect(other == nil)
    }

    /// The HUD names the actor the player last hurt while it lives and stays
    /// near. A blow from anyone else does not change it.
    @Test func theEngagedEnemyIsTheLivingActorThePlayerHurt() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.guardKey, feet: SIMD3(10, 0, 0))]
        let coordinator = Self.coordinator(world)
        #expect(coordinator.engagedEnemy(playerFeet: .zero) == nil)
        coordinator.shared.damage.applyHealthDamage(5, to: Self.guardKey, attacker: nil)
        #expect(coordinator.engagedEnemy(playerFeet: .zero) == nil)
        coordinator.shared.damage.applyHealthDamage(5, to: Self.guardKey, attacker: .player)
        #expect(coordinator.engagedEnemy(playerFeet: .zero)?.key == Self.guardKey)
        let far = SIMD3<Float>(CombatLoopWorldPart.enemyBarRange + 100, 0, 0)
        #expect(coordinator.engagedEnemy(playerFeet: far) == nil)
        world.actors = [
            CombatActorObservation(key: Self.guardKey, feet: SIMD3(10, 0, 0), isDead: true)
        ]
        #expect(coordinator.engagedEnemy(playerFeet: .zero) == nil)
    }

    @Test func meleeTargetsAreTheResidentActors() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.guardKey, feet: SIMD3(10, 0, 0))]
        let targets = Self.coordinator(world).meleeWorld.meleeTargets()
        #expect(targets.map(\.key) == [Self.guardKey])
        #expect(targets.first?.feet == SIMD3(10, 0, 0))
    }

    /// The perks are in the strike, so a fortify effect alone moves this term.
    @Test func theAttackMultiplierFoldsFortify() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        #expect(coordinator.meleeWorld.meleeAttackMultiplier(handType: .sword) == 1)
        let oneHanded = try #require(CombatFortifyBonus.oneHandedIndices.first)
        world.values[.player] = [oneHanded: 50]
        world.perkFactors[.modAttackDamage] = 2
        #expect(coordinator.meleeWorld.meleeAttackMultiplier(handType: .sword) == 1.5)
    }

    @Test func anUnawareTargetTakesASneakAttack() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        #expect(coordinator.shared.strikes.strike(
            CombatBlow(attacker: .player, handType: .dagger),
            on: Self.guardKey
        )
        .sneakMultiplier == 3)
        world.detects[Self.guardKey] = [.player]
        #expect(!coordinator.shared.strikes.strike(
            CombatBlow(attacker: .player, handType: .dagger),
            on: Self.guardKey
        )
        .isSneakAttack)
        #expect(!coordinator.shared.strikes.strike(
            CombatBlow(attacker: Self.guardKey, handType: .dagger),
            on: .player
        )
        .isSneakAttack)
    }

    /// UESP "Skyrim:Sneak": a melee sneak attack gives 12 times the ranged experience.
    @Test func aSneakAttackGivesSneakExperienceAndANotice() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let melee = coordinator.meleeWorld
        let dagger = CombatBlow(attacker: .player, handType: .dagger)
        func land(_ blow: CombatBlow) {
            melee.reportMeleeStrike(
                melee.meleeStrike(blow, on: Self.guardKey), blow: blow, on: Self.guardKey
            )
        }
        // Working out a strike, as the test for a kill move does, reports nothing.
        _ = melee.meleeStrike(dagger, on: Self.guardKey)
        #expect(world.skillUses.isEmpty)
        land(dagger)
        coordinator.projectileWorld.applyProjectileDamage(5, to: Self.guardKey, from: .player)

        #expect(world.skillUses.map(\.action) == [.sneakAttack, .sneakAttack])
        #expect(world.skillUses.map(\.amount) == [30, 2.5])
        #expect(coordinator.takeCommands().first
            == .showNotification("sSuccessfulSneakAttackMain3.0sSuccessfulSneakAttackEnd"))
        world.detects[Self.guardKey] = [.player]
        land(dagger)
        #expect(world.skillUses.count == 2)
    }

    @Test func theWeaponSkillOfTheAttackerScalesTheStrike() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        world.detects[Self.guardKey] = [.player]
        let twoHanded = try #require(ActorValueIdentity.index(named: "Two-Handed"))
        world.values[.player] = [twoHanded: 100]
        world.values[Self.guardKey] = [twoHanded: 100]
        #expect(coordinator.shared.strikes.strike(
            CombatBlow(attacker: .player, handType: .battleaxe),
            on: Self.guardKey
        )
        .skillMultiplier == 1.5)
        #expect(coordinator.shared.strikes.strike(
            CombatBlow(attacker: Self.guardKey, handType: .battleaxe),
            on: .player
        )
        .skillMultiplier == 3)
    }

    @Test func aBlockCostsAQuarterOfTheIncomingBlow() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let blocked = MeleeDamageResult(
            base: 20, blockedFraction: 0.5, applied: 10, attackMultiplier: 2
        )
        coordinator.meleeWorld.applyBlockStamina(blocked, to: .player)
        #expect(world.staminaDamage.map(\.amount) == [10])
        #expect(world.staminaDamage.map(\.key) == [.player])
    }

    @Test func zeroDamageNeverReachesTheWorld() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        #expect(!coordinator.meleeWorld.applyMeleeDamage(0, to: Self.guardKey))
        #expect(coordinator.meleeWorld.applyMeleeDamage(5, to: Self.guardKey))
        #expect(world.damage.map(\.amount) == [5])
    }

    @Test func thePlayersEventsGoToThePlayerGraph() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        #expect(coordinator.raiseCombatEvent("staggerStart", on: .player))
        #expect(coordinator.projectileWorld.raiseArcheryEvent("bowAttackStart"))
        #expect(world.raisedEvents == ["staggerStart", "bowAttackStart"])
    }

    @Test func healthFractionReadsTheWorldAndIsFullWithoutValues() {
        let world = FakeCoordinatorWorld()
        world.healths[Self.guardKey] = (current: 30, maximum: 120)
        let coordinator = Self.coordinator(world)
        #expect(coordinator.loopWorld.combatHealthFraction(of: Self.guardKey) == 0.25)
        #expect(coordinator.loopWorld.combatHealthFraction(of: .generated(2)) == 1)
    }

    @Test func turningCastingOffAnswersNoSpellsWithoutAsking() {
        let world = FakeCoordinatorWorld()
        world.casting[Self.guardKey] = CombatCastingFacts(magicka: 50, spells: [])
        let coordinator = Self.coordinator(world)
        coordinator.panels.isActorCastingEnabled = false
        #expect(coordinator.loopWorld.combatCasting(of: Self.guardKey) == .none)
        #expect(world.castingQueries.isEmpty)
        coordinator.panels.isActorCastingEnabled = true
        #expect(coordinator.loopWorld.combatCasting(of: Self.guardKey).magicka == 50)
        #expect(world.castingQueries == [Self.guardKey])
    }

    @Test func onlyAFinishedReleaseCountsAsACast() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let option = CombatSpellOption(spell: .generated(3), cost: 10, range: 1000)
        #expect(coordinator.loopWorld.releaseCombatCast(option, by: Self.guardKey))
        world.finishesCasts = false
        #expect(!coordinator.loopWorld.releaseCombatCast(option, by: Self.guardKey))
        #expect(coordinator.shared.actorCastCount == 1)
        #expect(coordinator.combatLoopSnapshot.actorCastCount == 1)
    }

    @Test func aStuckArrowIsRemovedOnlyIfThisCoordinatorSpawnedIt() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let cell = CellSceneLocation.interior(FormID(0x500))
        let arrow = StuckProjectile(
            base: FormID(0x1397D), location: cell,
            position: SIMD3(1, 2, 3), rotation: SIMD3(), host: nil
        )
        let key = try #require(coordinator.projectileWorld.spawnStuckProjectile(arrow))
        #expect(world.spawned.map(\.base) == [FormID(0x1397D)])
        coordinator.projectileWorld.removeStuckProjectile(.generated(9999))
        coordinator.projectileWorld.removeStuckProjectile(key)
        coordinator.projectileWorld.removeStuckProjectile(key)
        #expect(coordinator.takeCommands() == [.removeReference(key)])
    }

    @Test func transientsJoinTheProjectilesAndTheWorldsBodies() {
        let world = FakeCoordinatorWorld()
        world.bodyTransients = CombatTransientCounts(activeRagdolls: 2, awakeBodies: 5)
        world.trimmedBodies = CombatTransientCounts(activeRagdolls: 1, awakeBodies: 3)
        let coordinator = Self.coordinator(world)
        #expect(coordinator.loopWorld.combatTransients == CombatTransientCounts(
            activeRagdolls: 2, awakeBodies: 5
        ))
        let removed = coordinator.loopWorld.trimCombatTransients(to: .standard)
        #expect(removed == CombatTransientCounts(activeRagdolls: 1, awakeBodies: 3))
    }

    @Test func theHostilityControlActsOnTheSelectedActor() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.guardKey, feet: SIMD3(), name: "Guard")]
        let coordinator = Self.coordinator(world)
        coordinator.panels.selectedActorIsHostile = true
        #expect(coordinator.combatLoopSnapshot.lastActionText
            == "Hostility: no resident actor to act on.")
        world.selected = Self.guardKey
        coordinator.panels.selectedActorIsHostile = true
        #expect(world.hostilities[Self.guardKey] == .hostile)
        #expect(coordinator.panels.selectedActorIsHostile)
        #expect(coordinator.combatLoopSnapshot.lastActionText == "Hostility: Guard is now hostile.")
    }
}

@MainActor
struct CombatCriticalStatTests {
    private static let target = ReferenceKey.generated(1)

    /// docs/skyrim/progression/statistics.md, Critical hits: a living target only.
    @Test func aSneakAttackOnALivingTargetCountsItsStats() {
        let world = FakeCoordinatorWorld()
        world.perkEntriesOwned = [.modSneakAttackMult]
        let coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        let melee = coordinator.meleeWorld
        let dagger = CombatBlow(attacker: .player, handType: .dagger)
        world.healths[Self.target] = (current: 0, maximum: 50)
        melee.reportMeleeStrike(
            melee.meleeStrike(dagger, on: Self.target), blow: dagger, on: Self.target
        )
        #expect(!coordinator.takeCommands().contains(.incrementStat("Sneak Attacks")))

        world.healths[Self.target] = (current: 50, maximum: 50)
        melee.reportMeleeStrike(
            melee.meleeStrike(dagger, on: Self.target), blow: dagger, on: Self.target
        )
        let stats = coordinator.takeCommands().filter {
            if case .incrementStat = $0 {
                true
            } else {
                false
            }
        }
        #expect(stats == [
            .incrementStat("Critical Strikes"), .incrementStat("Sneak Attacks"),
            .incrementStat("Backstabs")
        ])
    }

    /// The sound belongs to the player's critical hit on a living actor.
    @Test func aCriticalHitShowsItsNoticeWithASound() {
        let world = FakeCoordinatorWorld()
        let coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        world.healths[Self.target] = (current: 50, maximum: 50)
        var strike = WeaponStrike.plain
        strike.isCritical = true
        let strikes = coordinator.shared.strikes
        strikes.reportCriticalStrike(
            strike, blow: CombatBlow(attacker: .generated(2), handType: .sword), on: Self.target
        )
        strikes.reportCriticalStrike(
            strike, blow: CombatBlow(attacker: .player, handType: .sword), on: Self.target
        )
        let notice = CombatCommand.showSoundNotification(
            "Critical Strike on Bandit", sound: "UISneakAttack"
        )
        #expect(coordinator.takeCommands() == [notice])
    }
}
