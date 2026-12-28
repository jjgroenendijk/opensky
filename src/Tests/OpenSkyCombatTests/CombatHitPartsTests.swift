// The melee and projectile worlds over a fake `CombatWorld`: the reads of the
// shared strike, block, and perk parts, and the commands each request queues.

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CombatHitPartsTests {
    private static let foe = ReferenceKey.generated(7)
    private static let staminaIndex = ActorValueIdentity.index(named: "Stamina") ?? 0

    private static func coordinator(_ world: FakeCoordinatorWorld) -> CombatCoordinator {
        CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    @Test func theMeleeWorldReadsTheBlockAndPerkParts() {
        let world = FakeCoordinatorWorld()
        world.perkFactors[.modPowerAttackStamina] = 2
        let part = Self.coordinator(world).meleeWorld
        let blow = CombatBlow(attacker: .player, handType: .sword, baseDamage: 8)
        #expect(part.meleeBlock(of: Self.foe) == nil)
        #expect(part.meleeBlocker(of: Self.foe) == MeleeBlocker())
        #expect(part.meleeBlockPerks(0.4, of: Self.foe) == 0.4)
        #expect(part.meleeResolvedWeapon(nil) == nil)
        #expect(!part.meleeSweeps(blow))
        #expect(part.meleePowerAttackStamina(5, weapon: nil) == 10)
        #expect(part.meleeAttackData(event: "attackStart") == nil)
        part.applyMeleeHitSpell(blow, on: Self.foe)
        #expect(world.spellHits.isEmpty)
        #expect(!part.canPowerBash())
        #expect(!part.meleeBashesWithShield)
        #expect(!part.meleeBlockGear(of: Self.foe).wearsShield)
        #expect(part.meleeShieldBashImpactDataSet() == nil)
    }

    @Test func aPowerAttackNeedsStaminaToStart() {
        let world = FakeCoordinatorWorld()
        let part = Self.coordinator(world).meleeWorld
        #expect(part.hasMeleeStamina)
        world.values[.player] = [Self.staminaIndex: 0.5]
        #expect(part.hasMeleeStamina)
        world.values[.player] = [Self.staminaIndex: 0]
        #expect(!part.hasMeleeStamina)
        part.payMeleeStamina(10)
        #expect(world.attackStamina.map(\.amount) == [10])
    }

    /// An NPC pays as the player does, with its own perks: (20 + 10) * 2 * 2 * 0.5.
    @Test func anNPCPaysForItsHitFrame() {
        let world = FakeCoordinatorWorld()
        world.perkFactors[.modPowerAttackStamina] = 2
        var data = RaceAttack.Properties()
        data.flags = .powerAttack
        data.staminaMultiplier = 0.5
        let sword = MeleeWeaponProfile(damage: 1, reach: 1, handType: .sword, weight: 10)
        let part = Self.coordinator(world).loopWorld
        part.payCombatHitFrame(
            NPCAttack(event: "attackPowerStart", data: data), rightHand: sword, of: Self.foe
        )
        #expect(world.attackStamina.map(\.key) == [Self.foe])
        #expect(world.attackStamina.map(\.amount) == [60])
        part.payCombatHitFrame(
            NPCAttack(event: "attackStart", data: RaceAttack.Properties()), rightHand: sword,
            of: Self.foe
        )
        #expect(world.attackStamina.count == 1, "a normal attack is free")
    }

    @Test func impactsAreQueuedAsCommands() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        let impact = ResolvedMeleeImpact(sound: FormID(0x51))
        let at = SIMD3<Float>(1, 2, 3)
        coordinator.meleeWorld.playMeleeImpact(impact, at: at)
        #expect(coordinator.takeCommands() == [.playImpact(impact, at: at)])
        var mark = impact
        mark.isProjectileMark = true
        coordinator.projectileWorld.playProjectileImpact(impact, at: at)
        coordinator.projectileWorld.noteProjectileSound(level: 3, at: at, by: .player)
        coordinator.projectileWorld.showArcheryNotice("No arrows")
        let launch = HazardLaunch(creator: .player, area: 10, duration: 5)
        coordinator.projectileWorld.placeImpactHazard(FormID(0x52), at: at, launch: launch)
        #expect(coordinator.takeCommands() == [
            .playImpact(mark, at: at), .detectionEvent(owner: .player, level: 3, at: at),
            .showNotification("No arrows"),
            .placeLaunchedHazard(FormID(0x52), at: at, launch: launch)
        ])
    }

    @Test func theProjectileWorldReadsTheResidentWorld() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(5, 0, 0))]
        world.perkMultipliers[.player] = 1.5
        let coordinator = Self.coordinator(world)
        let part = coordinator.projectileWorld
        #expect(coordinator.projectileTargets().map(\.key) == [Self.foe, .player])
        let query = ShapeSweepQuery.sphere(
            center: .zero, radius: 1, direction: SIMD3(1, 0, 0), maximumDistance: 10
        )
        #expect(coordinator.sweepProjectile(query) == nil)
        #expect(part.residentProjectileCells().isEmpty)
        #expect(part.projectileIsSneakAttack(by: .player, on: Self.foe))
        #expect(!part.projectileIsSneakAttack(by: Self.foe, on: .player))
        #expect(!part.consumeArrow(FormID(0x1)))
        #expect(!part.giveRecoveredArrow(FormID(0x1), to: Self.foe))
        #expect(part.arrowRecoveryMultiplier(of: .player) == 1.5)
    }

    /// The player stands at the origin, in the line of the foe's arrow.
    @Test func anArrowOfAnNPCHitsThePlayer() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(500, 0, 0))]
        let coordinator = Self.coordinator(world)
        let runtime = ProjectileRuntime(settings: .synthetic, world: coordinator.projectileWorld)
        let profile = ProjectileProfile(
            speed: 3000, gravityFactor: 0, range: 4000, collisionRadius: 2
        )
        let height = PlayerCapsule.standard.height / 2
        _ = runtime.fire(
            ProjectileShot.arrow(
                profile: profile,
                damage: ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 0),
                weapon: FormID(0x0001_397E)
            ),
            from: ProjectileShooter(
                key: Self.foe, origin: SIMD3(500, 0, height), aim: SIMD3(-1, 0, 0),
                isFirstPerson: false, location: nil
            )
        )
        for _ in 0 ..< 30 {
            _ = runtime.advance(by: 1.0 / 60)
        }
        #expect(world.damage.map(\.key) == [.player])
    }

    @Test func aLaunchWithAMuzzleFlashQueuesIt() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        let runtime = ProjectileRuntime(settings: .synthetic, world: coordinator.projectileWorld)
        var profile = ProjectileProfile(
            speed: 1000,
            gravityFactor: 0,
            range: 4000,
            collisionRadius: 2
        )
        profile.visuals.muzzleFlashModel = "effects\\flash.nif"
        profile.visuals.muzzleFlashDuration = 0.1
        _ = runtime.fire(ProjectileShot.arrow(
            profile: profile,
            damage: ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 0),
            weapon: FormID(0x0001_397E)
        ))
        let flashes = coordinator.takeCommands().filter {
            if case .muzzleFlash = $0 {
                return true
            }
            return false
        }
        #expect(flashes.count == 1)
    }
}

/// The rule parts over the shared state: damage, falls, difficulty, gear, and perks.
@MainActor
struct CombatRulePartsTests {
    private static let foe = ReferenceKey.generated(7)

    private static func coordinator(_ world: FakeCoordinatorWorld) -> CombatCoordinator {
        CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    @Test func aHardFallHurtsAndIsRemembered() {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        #expect(coordinator.applyFall(height: 2000, speed: 3000, to: Self.foe) > 0)
        #expect(coordinator.lastFall?.actor == Self.foe)
        #expect(world.damage.map(\.key) == [Self.foe])
        #expect(coordinator.applyFall(height: 1, speed: 1, to: Self.foe) == 0)
    }

    /// Above 500 damage the landing is heavy. The difficulty lowers the damage, but not the
    /// value that picks the sound, and an NPC gets no sound.
    @Test func aHardLandingOfThePlayerNamesItsSound() throws {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        coordinator.difficulty = .novice
        for (height, name) in [(Float(1400), "FSTLandHardHeavy"), (900, "FSTLandHardLight")] {
            coordinator.applyFall(height: height, speed: 3000, to: .player)
            let fall = try #require(coordinator.lastFall)
            #expect(fall.hardLandingSound == name)
            #expect(fall.perkedDamage > fall.damage && fall.damage > 0)
        }
        coordinator.applyFall(height: 1, speed: 1, to: .player)
        #expect(coordinator.lastFall?.hardLandingSound == nil)
        coordinator.applyFall(height: 1400, speed: 3000, to: Self.foe)
        #expect(coordinator.lastFall?.hardLandingSound == nil)
    }

    @Test func aFlyingRaceTakesNoFallDamage() {
        let world = FakeCoordinatorWorld()
        world.flyers = [.player]
        let coordinator = Self.coordinator(world)
        #expect(coordinator.applyFall(height: 2000, speed: 3000, to: .player) == 0)
        #expect(coordinator.lastFall?.hardLandingSound == nil)
    }

    @Test func aKnockBackNeedsHealthAndAnImpulseWorld() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(50, 0, 0))]
        let coordinator = Self.coordinator(world)
        #expect(coordinator.forceKnockBack(Self.foe, damage: 90) == nil)
        world.healths[Self.foe] = (current: 10, maximum: 100)
        #expect(coordinator.impulses == nil)
        #expect(coordinator.forceKnockBack(Self.foe, damage: 90) == nil)
        let impulseWorld = FakeImpulseWorld()
        coordinator.explosions.impulses = ImpulseRuntime(world: impulseWorld)
        let knock = coordinator.forceKnockBack(Self.foe, damage: 90)
        #expect((knock != nil) == !(impulseWorld.knocks.isEmpty && impulseWorld.downs.isEmpty))
    }

    @Test func onlyThePlayersDestructionUseFollowsTheDifficulty() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        coordinator.difficulty = .legendary
        #expect(coordinator.difficulty == .legendary)
        let use = SkillUseEvent(
            actor: .player, action: .spellEffect(skill: CombatShared.CombatDamage.destructionIndex),
            amount: 10
        )
        #expect(coordinator.adjustingForDifficulty(use).actor == .player)
        let other = SkillUseEvent(actor: Self.foe, action: .sneakAttack, amount: 10)
        #expect(coordinator.adjustingForDifficulty(other) == other)
    }

    @Test func theBowZoomRunsAtFullSpeedWhenNotZoomed() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        coordinator.isTimeSlowed = true
        #expect(coordinator.isTimeSlowed)
        #expect(coordinator.bowZoomTimeScale == 1)
        #expect(coordinator.shared.gear.bowZoomConditions(bow: nil).timeIsSlowed)
    }

    @Test func thePerkTermsReadTheirEntryPoints() {
        let world = FakeCoordinatorWorld()
        world.perkAddends[.modBowZoom] = 0.5
        world.perkFactors[.modFallingDamage] = 0.25
        world.perkMultipliers[.player] = 2
        let perks = Self.coordinator(world).shared.perks
        #expect(perks.bowZoomAmount(bow: nil) == 0.5)
        #expect(perks.fallingDamage(40, on: .player) == 10)
        #expect(perks.arrowRecoveryMultiplier(of: .player) == 2)
    }

    @Test func aFrameOfMeleeAndArcheryRunsWithoutGear() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        #expect(coordinator.melee != nil && coordinator.loop != nil)
        #expect(coordinator.items == nil)
        coordinator.isWeaponDrawn = true
        _ = coordinator.isWeaponDrawn
        _ = coordinator.advanceMelee(events: [], intent: .still, isPlayerControlled: true)
        let commands = coordinator.advanceArchery(
            events: [], intent: .still, isPlayerControlled: true, delta: 1.0 / 60
        )
        #expect(commands.isEmpty)
    }

    /// The player's own melee state answers what an NPC's hit finds it doing.
    @Test func theHitFactsReadThePlayersGuardAndSwing() throws {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        let melee = try #require(coordinator.melee)
        melee.weapon = MeleeWeaponProfile(damage: 5, reach: 1, handType: .sword)
        func facts() -> HitReactionFacts {
            coordinator.loopWorld.combatHitFacts(
                from: Self.foe, on: .player, event: CombatGraphNames.attackStart, weaponStagger: 1
            )
        }
        melee.handleGraphEvents([CombatGraphNames.blockStart])
        #expect(facts().targetBlocks && facts().guardArmor == 0, "the weapon is not drawn")
        melee.finishDraw()
        #expect(facts().guardArmor == 10)
        melee.handleGraphEvents([CombatGraphNames.blockStop, CombatGraphNames.attackStart])
        #expect(facts().targetAttacks && !facts().targetBlocks)
        melee.handleGraphEvents([CombatGraphNames.staggerStart])
        #expect(facts().targetStaggered && !facts().targetAttacks)
    }

    /// The page's example: a blow from 30 degrees to the side is blocked, from 40 it is not.
    @Test func aGuardStopsOnlyBlowsFromItsFront() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = Self.coordinator(world)
        let melee = try #require(coordinator.melee)
        melee.handleGraphEvents([CombatGraphNames.blockStart])
        let part = coordinator.loopWorld
        let facing = coordinator.shared.meleeAttacker.facing
        for (degrees, blocks) in [(Float(30), true), (-30, true), (40, false), (180, false)] {
            let angle = facing + degrees * .pi / 180
            let feet = coordinator.shared.meleeAttacker.feet
                + 100 * SIMD3(cosf(angle), sinf(angle), 0)
            world.actors = [CombatActorObservation(key: Self.foe, feet: feet)]
            #expect((part.combatBlock(of: .player, from: Self.foe) != nil) == blocks)
            #expect(part.combatHitFacts(
                from: Self.foe, on: .player, event: CombatGraphNames.attackStart, weaponStagger: 1
            ).targetBlocks == blocks)
        }
        #expect(part.combatBlock(of: .player) != nil, "the guard itself stays up")
    }

    /// Dead, in a kill move, knocked down, or in god mode: no stagger.
    @Test func theHitFactsSkipATargetThatCannotReact() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(100, 0, 0))]
        let part = Self.coordinator(world).meleeWorld
        func reacts() -> Bool {
            part.meleeHitFacts(on: Self.foe, event: "attackStart", weaponStagger: 1).targetReacts
        }
        #expect(reacts())
        world.healths[Self.foe] = (0, 100)
        #expect(!reacts())
        world.healths[Self.foe] = (50, 100)
        world.inKillMove = [Self.foe]
        #expect(!reacts())
        world.inKillMove = []
        world.knockedDown = [Self.foe]
        #expect(!reacts())
        world.knockedDown = []
        world.unhurt = [Self.foe]
        #expect(!reacts())
    }

    /// Only the player's own blow on another actor gives the strike rumble.
    @Test func thePlayersBlowQueuesItsRumble() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        let damage = coordinator.shared.damage
        damage.applyHealthDamage(5, to: Self.foe, attacker: .player, kind: .melee)
        damage.applyHealthDamage(5, to: Self.foe, attacker: .player, kind: .ranged)
        damage.applyHealthDamage(5, to: .player, attacker: Self.foe, kind: .melee)
        let struck = coordinator.takeCommands().filter {
            if case .playerStruck = $0 { true } else { false }
        }
        #expect(struck == [.playerStruck(blocked: false)])
    }

    /// A bow always staggers when its hit has a magnitude; a spell projectile has none.
    @Test func aLandedArrowStaggersByTheHitRule() throws {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: SIMD3(100, 0, 0))]
        var draw = RaceAttack.Properties()
        draw.stagger = 1
        world.attackDatas[.player] = [ArcheryGraphNames.bowAttackStart: draw]
        let coordinator = Self.coordinator(world)
        let loop = try #require(coordinator.loop)
        let reactions = ArrowReactions(shared: coordinator.shared, loop: loop)
        let bow = MeleeWeaponProfile(damage: 10, reach: 0, stagger: 1, handType: .bow)
        func trace(damage: Float, target: ReferenceKey? = Self.foe) -> ProjectileTrace {
            ProjectileTrace(
                endPosition: .zero, flightTime: 0, travelled: 0, drop: 0, outcome: .hitActor,
                target: target, appliedDamage: damage, material: nil, stuck: false,
                spellHit: nil, provokes: true
            )
        }
        #expect(reactions.land(trace(damage: 5), bow: bow) == Self.foe)
        #expect(world.actorGraphEvents[Self.foe] == [CombatGraphNames.staggerStart])
        #expect(world.actorGraphVariables[Self.foe]?[CombatGraphNames.staggerMagnitude] != nil)
        #expect(world.actorGraphVariables[Self.foe]?[CombatGraphNames.staggerDirection] != nil)
        #expect(coordinator.shared.hitReactions.last?.hit.isMelee == false)
        world.perkFactors[.modTargetStagger] = 2
        world.perkFactors[.modIncomingStagger] = 0.25
        _ = reactions.land(trace(damage: 5), bow: bow)
        #expect(coordinator.shared.hitReactions.last?.hit.perkMultiplier == 0.5)
        world.perkFactors = [:]
        #expect(reactions.land(trace(damage: 0), bow: bow) == nil)
        #expect(reactions.land(trace(damage: 5, target: nil), bow: bow) == nil)
        let weak = MeleeWeaponProfile(damage: 10, reach: 0, handType: .bow)
        #expect(reactions.land(trace(damage: 5), bow: weak) == nil)
        // A crossbow reads its own attack event, which has no attack data here.
        let crossbow = MeleeWeaponProfile(damage: 10, reach: 0, stagger: 1, handType: .crossbow)
        #expect(reactions.land(trace(damage: 5), bow: crossbow) == nil)
        // The bonus of the attacker's perks staggers without any other value.
        let bonus = try #require(ActorValueIdentity.index(named: "BowStaggerBonus"))
        world.values[.player] = [bonus: 0.4]
        #expect(reactions.land(trace(damage: 5), bow: weak) == Self.foe)
    }

    /// An NPC's arrow uses the stagger value its own bow gave the arrow.
    @Test func anNPCArrowStaggersThePlayerByTheHitRule() throws {
        let world = FakeCoordinatorWorld()
        var draw = RaceAttack.Properties()
        draw.stagger = 1
        world.attackDatas[Self.foe] = [ArcheryGraphNames.bowAttackStart: draw]
        let coordinator = Self.coordinator(world)
        let loop = try #require(coordinator.loop)
        let reactions = ArrowReactions(shared: coordinator.shared, loop: loop)
        var arrow = ArrowPayload(damage: ArcheryDamage.resolve(
            bowDamage: 10, arrowDamage: 5
        ))
        arrow.stagger = 1
        var trace = ProjectileTrace(
            endPosition: .zero, flightTime: 0, travelled: 0, drop: 0, outcome: .hitActor,
            target: .player, appliedDamage: 5, material: nil, stuck: false,
            spellHit: nil, provokes: true
        )
        trace.shooter = Self.foe
        trace.arrow = arrow
        let unarmed = MeleeWeaponProfile(damage: 0, reach: 0)
        #expect(reactions.land(trace, bow: unarmed) == .player)
        #expect(world.raisedEvents.contains(CombatGraphNames.staggerStart))
        let report = try #require(coordinator.shared.hitReactions.last)
        #expect(report.attacker == Self.foe)
        #expect(report.hit.isPlayerTarget)
        trace.arrow?.stagger = 0
        #expect(reactions.land(trace, bow: unarmed) == nil)
    }

    @Test func thePanelSwitchesWriteTheSharedState() {
        let coordinator = Self.coordinator(FakeCoordinatorWorld())
        coordinator.panels.usesCombatTemperament = false
        #expect(!coordinator.shared.usesTemperament)
        coordinator.panels.isActorCastingEnabled = false
        #expect(!coordinator.panels.isActorCastingEnabled)
    }

    @Test func theCoordinatorAnswersForTheWorldsActors() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero)]
        world.hostilities[Self.foe] = .hostile
        let coordinator = Self.coordinator(world)
        #expect(coordinator.combatActor(key: Self.foe)?.key == Self.foe)
        #expect(coordinator.combatHostility(of: Self.foe) == .hostile)
    }
}

/// The ragdoll loader built over a collision library finds nothing for a missing model.
@MainActor
struct RagdollDefinitionLoadingTests {
    @Test func aMissingSkeletonModelLoadsNoRagdoll() {
        let library = NIFCollisionLibrary(fileSystem: InMemoryFileSource())
        let load = RagdollDefinitionLoading.definitionLoader(library)
        #expect(load("actors\\missing.nif", FakeRagdollSessionWorld.skeleton, 1) == nil)
        let data = RagdollSessionData(collisionModels: library, materials: .empty)
        let skeleton = FakeRagdollSessionWorld.skeleton
        #expect(data.loadDefinition?("actors\\missing.nif", skeleton, 1) == nil)
    }
}
