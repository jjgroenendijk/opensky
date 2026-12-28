// The combat loop from hostility to a landed blow: detect, approach along a
// navmesh, attack, blocks on both sides, and stagger. `CombatLoopDisengageTests`
// covers flee, search, give-up, and package resumption. Both drive whole fixed
// steps against `FakeCombatWorld`, so a fight repeats exactly.

@testable import OpenSkyActorsInterface
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import simd
import Testing

@MainActor
struct CombatLoopRuntimeTests {
    private typealias Fixture = CombatLoopFixture

    // MARK: - Hostility and entry

    @Test func anUntouchedActorIsNeutralAndTheWorldIsCalm() {
        let (runtime, world) = Fixture.session()
        #expect(world.actors.count == 1)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.hostility(of: Fixture.opponent) == .neutral)
        #expect(!runtime.state.isPlayerInCombat)
    }

    @Test func hittingAnActorMakesItHostileAndPutsItInTheFight() {
        let (runtime, world) = Fixture.session()
        runtime.notePlayerHits([Fixture.opponent])
        #expect(world.hostility[Fixture.opponent] == .hostile)

        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.state.isPlayerInCombat)
        #expect(runtime.state.target == Fixture.opponent)
        #expect(runtime.activity(of: Fixture.opponent) != .notFighting)
    }

    @Test func anAllyOutOfCombatTakesABlowWithoutFightingBack() {
        let (runtime, world) = Fixture.session()
        world.reactions[Fixture.opponent] = .ally
        runtime.notePlayerHits([Fixture.opponent])
        #expect(world.hostility[Fixture.opponent] != .hostile)
        #expect(runtime.friendlyHits(on: Fixture.opponent) == 1)
        world.reactions[Fixture.opponent] = .friend
        runtime.notePlayerHits([Fixture.opponent])
        #expect(world.hostility[Fixture.opponent] == .hostile)
    }

    /// The player's own summon has the limits of an ally, whatever its reaction is.
    @Test func aCommandedActorCountsTheBlowLikeAnAlly() {
        let (runtime, world) = Fixture.session()
        world.reactions[Fixture.opponent] = .enemy
        runtime.command(Fixture.opponent, by: .player)
        runtime.notePlayerHits([Fixture.opponent])
        #expect(world.hostility[Fixture.opponent] != .hostile)
        #expect(runtime.friendlyHits(on: Fixture.opponent) == 1)
        let ages = runtime.friendlyHitAges()
        let (later, _) = Fixture.session()
        later.restoreFriendlyHits(ages)
        #expect(later.friendlyHits(on: Fixture.opponent) == 1)
    }

    /// The player has no machine, so it reads the fight its opponents are in.
    @Test func thePlayerFightsWhileAnOpponentDoesAndTargetsIt() {
        let (runtime, world) = Fixture.session()
        #expect(world.actors.count == 1)
        #expect(runtime.activity(of: .player) == .notFighting)
        #expect(runtime.combatTarget(of: .player) == nil)

        runtime.notePlayerHits([Fixture.opponent])
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.activity(of: .player) == .fighting)
        #expect(runtime.combatTarget(of: .player) == Fixture.opponent)
        #expect(runtime.combatTarget(of: Fixture.opponent) == .player)
    }

    @Test func provokingTwiceWritesOnce() {
        let (runtime, world) = Fixture.session()
        #expect(runtime.provoke(Fixture.opponent))
        #expect(!runtime.provoke(Fixture.opponent))
        #expect(world.hostilityWrites == 1)
    }

    @Test func thePlayerCannotBeProvoked() {
        let (runtime, world) = Fixture.session()
        #expect(!runtime.provoke(.player))
        #expect(world.hostility.isEmpty)
    }

    /// Scope point 5: detection of an actor the world already marks hostile
    /// starts the fight without waiting for damage.
    @Test func aHostileActorThatPerceivesThePlayerStartsFightingUnhit() {
        let (runtime, world) = Fixture.session()
        runtime.setHostility(.hostile, on: Fixture.opponent)
        Fixture.run(runtime, seconds: 1)
        #expect(!runtime.state.isPlayerInCombat)
        #expect(runtime.phase(of: Fixture.opponent) == .idle)

        world.awareness[Fixture.opponent] = .detected(at: world.player.feet)
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.state.isPlayerInCombat)
        #expect(runtime.state.engagedCount == 1)
        #expect(world.damage[.player] == nil)
    }

    @Test func oneStepReadsEachActorsHostilityOnce() {
        let (runtime, world) = Fixture.session()
        runtime.setHostility(.hostile, on: Fixture.opponent)

        let steps = (0 ..< 3).reduce(0) { total, _ in
            total + runtime.advance(by: CombatLoopRuntime.fixedStepSeconds)
        }

        #expect(steps == 3)
        #expect(world.hostilityReads == steps * world.actors.count)
        #expect(runtime.state.hostileCount == 1)
    }

    @Test func hostilityWithoutPerceptionIsNotYetCombat() {
        let (runtime, world) = Fixture.session()
        runtime.setHostility(.hostile, on: Fixture.opponent)
        Fixture.run(runtime, seconds: 4)
        #expect(runtime.state.hostileCount == 1)
        #expect(runtime.state.engagedCount == 0)
        #expect(!runtime.state.isPlayerInCombat)
        #expect(world.musicChanges.isEmpty)
    }

    // MARK: - Approach

    @Test func anActorOutOfReachWalksTowardThePlayerThroughTheMover() {
        let (runtime, world) = Fixture.session(feet: Fixture.farFeet)
        Fixture.engage(runtime, world)

        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.phase(of: Fixture.opponent) == .approaching)
        #expect(world.moveRequests.first?.key == Fixture.opponent)
        #expect(world.moveRequests.first?.point == world.player.feet)
        #expect(world.damage[.player] == nil)
    }

    @Test func arrivingInsideReachStopsTheWalkAndStartsTheAttackCadence() {
        let (runtime, world) = Fixture.session(feet: Fixture.farFeet)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)

        // What the mover would have done by now.
        world.place(Fixture.opponent, at: Fixture.closeFeet)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)

        #expect(world.stopRequests.contains(Fixture.opponent))
        #expect(runtime.incomingHitCount == 1)
        #expect(world.damage[.player] == 12)
    }

    // MARK: - Attacking

    @Test func anEngagedActorAttacksThePlayerThroughTheShippingDamagePath() {
        let (runtime, world) = Fixture.session(weaponDamage: 12)
        Fixture.engage(runtime, world)

        Fixture.run(runtime, seconds: Fixture.cycleSeconds)

        #expect(runtime.incomingHitCount == 1)
        #expect(world.damage[.player] == 12)
        #expect(runtime.behaviors[Fixture.opponent]?.contactCount == 1)
    }

    @Test func aBlockedBlowIsReducedByThePinnedFormula() {
        let (runtime, world) = Fixture.session(weaponDamage: 12)
        world.blocks[.player] = .weapon
        Fixture.engage(runtime, world)

        Fixture.run(runtime, seconds: Fixture.cycleSeconds)

        let expected = MeleeDamage.resolve(
            weapon: MeleeWeaponProfile(damage: 12, reach: 1),
            block: .weapon,
            settings: .synthetic,
            isBareHanded: true
        )
        #expect(expected.wasBlocked)
        #expect(runtime.incomingTrace.last?.damage == expected)
        #expect(world.damage[.player] == expected.applied)
    }

    /// Scope point 2, the other direction: an NPC's raised guard is what
    /// `combatBlock(of:)` answers for it, so the player's own hit resolves
    /// through the same formula.
    @Test func anNPCsRaisedGuardIsWhatTheBlockSeamAnswers() {
        let (runtime, world) = Fixture.session(blockChance: 1)
        Fixture.engage(runtime, world)

        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(runtime.phase(of: Fixture.opponent) == .blocking)
        #expect(runtime.blockKind(of: Fixture.opponent) == .weapon)

        let blocked = MeleeDamage.resolve(
            weapon: MeleeWeaponProfile(damage: 20, reach: 1),
            block: runtime.blockKind(of: Fixture.opponent),
            settings: .synthetic
        )
        #expect(blocked.wasBlocked)
        #expect(blocked.applied < 20)
    }

    @Test func anActorWithItsGuardDownBlocksNothing() {
        let (runtime, world) = Fixture.session(blockChance: 0)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 4)
        #expect(runtime.blockKind(of: Fixture.opponent) == nil)
    }

    @Test func aBlowOutOfReachLandsNothing() {
        let (runtime, world) = Fixture.session(feet: Fixture.farFeet)
        // Forced, so the actor keeps swinging where it stands rather than
        // needing a mover this fake does not run.
        runtime.startCombat(Fixture.opponent, with: .player)
        world.movementSucceeds = false

        Fixture.run(runtime, seconds: Fixture.cycleSeconds * 2)

        #expect(runtime.incomingHitCount == 0)
        #expect(world.damage[.player] == nil)
    }

    @Test func aLandedBlowWritesTheStaggerMagnitudeBeforeItsEvent() {
        let (runtime, world) = Fixture.session(weaponDamage: 7, stagger: 1)
        runtime.tuning.staggers.attackChance = 100
        Fixture.engage(runtime, world)

        Fixture.run(runtime, seconds: Fixture.cycleSeconds)

        // Stagger 1 over the player's mass of 2.5, less (2.5 - 2.1) x 0.15.
        #expect(world.raised.contains(CombatGraphNames.staggerStart))
        guard case let .real(magnitude) = world.variables[CombatGraphNames.staggerMagnitude]
        else {
            Issue.record("no stagger magnitude was written")
            return
        }
        #expect(abs(magnitude - 0.34) < 0.0001)
        #expect(world.wroteMagnitudeBeforeStagger)
        #expect(runtime.incomingTrace.last?.playedReaction == true)
    }

    @Test func theDamageFlashDecaysToZero() {
        // The world is bound rather than discarded: `CombatLoopRuntime` holds
        // it weakly, exactly as the other directors hold theirs, so a `_` here
        // would let ARC free it and the fight would silently not happen.
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        // Sampled on the step the blow lands rather than at the end of the run:
        // the flash is raised inside that step and decays from the same step
        // onward, so by the end of the recovery — which is longer than the
        // decay — it is legitimately back at zero.
        var flashAtBlow: Float = 0
        var elapsed: Float = 0
        while elapsed < Fixture.cycleSeconds {
            runtime.advance(by: CombatLoopRuntime.fixedStepSeconds)
            elapsed += CombatLoopRuntime.fixedStepSeconds
            if runtime.incomingHitCount == 1, flashAtBlow == 0 {
                flashAtBlow = runtime.playerDamageFlash
            }
        }

        #expect(runtime.incomingHitCount == 1)
        #expect(flashAtBlow > 0.9)
        // Not `== 0`: the decay is a float subtraction per step and lands a
        // rounding error short of zero on some step counts.
        #expect(runtime.playerDamageFlash < 0.001)
    }

    @Test func theOpponentPlaysItsAttackClipWhenTheAttackStarts() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds)
        #expect(world.clips.contains { $0.clip == .attack && $0.key == Fixture.opponent })
    }

    @Test func anOpponentWithTwoWeaponsAlsoSwingsItsLeftHand() {
        let (runtime, world) = Fixture.session()
        world.weapons[Fixture.opponent] = MeleeWeaponProfile(damage: 5, reach: 1, handType: .sword)
        world.leftWeapons[Fixture.opponent] = MeleeWeaponProfile(
            damage: 3, reach: 1, handType: .dagger
        )
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds * 3)
        #expect(world.clips.contains { $0.clip == .leftAttack && $0.key == Fixture.opponent })
        #expect((runtime.strikes[Fixture.opponent]?.count ?? 0) >= 2)
    }

    @Test func hittingTheOpponentStaggersItAndPlaysTheStaggerClip() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: CombatBehaviorSettings.standard.attackIntervalSeconds)

        runtime.notePlayerHits([Fixture.opponent], staggered: [Fixture.opponent])

        #expect(runtime.phase(of: Fixture.opponent) == .staggered)
        #expect(world.clips.contains { $0.clip == .stagger && $0.key == Fixture.opponent })
    }

    /// A graph that plays the stagger keeps the mark until its end event, at most 3 s.
    @Test func theGraphEndsAnNPCsStaggerMark() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        runtime.notePlayerHits([Fixture.opponent], staggered: [Fixture.opponent])
        runtime.hearGraphEvent(CombatGraphNames.staggerStart, from: Fixture.opponent)
        Fixture.run(runtime, seconds: 2)
        #expect(runtime.phase(of: Fixture.opponent) == .staggered)
        runtime.hearGraphEvent(CombatGraphNames.staggerStop, from: Fixture.opponent)
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.phase(of: Fixture.opponent) != .staggered)

        runtime.notePlayerHits([Fixture.opponent], staggered: [Fixture.opponent])
        runtime.hearGraphEvent(CombatGraphNames.staggerStart, from: Fixture.opponent)
        Fixture.run(runtime, seconds: 3.1)
        #expect(runtime.phase(of: Fixture.opponent) != .staggered)
        runtime.hearGraphEvent(CombatGraphNames.staggerStart, from: Fixture.second)
        #expect(runtime.behaviors[Fixture.second] == nil)
    }

    @Test func aHitThatDidNotStaggerLeavesTheAttackRunning() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: CombatBehaviorSettings.standard.attackIntervalSeconds)

        runtime.notePlayerHits([Fixture.opponent])

        #expect(runtime.phase(of: Fixture.opponent) != .staggered)
        #expect(!world.clips.contains { $0.clip == .stagger && $0.key == Fixture.opponent })
    }
}
