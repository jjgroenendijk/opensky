// The aggro radius: the zones, the warn timer, and the loop turning a warned actor
// hostile (docs/skyrim/ai/aggro-radius.md).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct AggroRadiusTests {
    private typealias Fixture = CombatLoopFixture

    private let radius = AggroRadius(warn: 2048, warnOrAttack: 1024, attack: 256)

    @Test func theInnermostZoneThatHoldsTheDistanceWins() {
        #expect(AggroRadiusRule.zone(distance: 3000, radius: radius) == .outside)
        #expect(AggroRadiusRule.zone(distance: 2000, radius: radius) == .warn)
        #expect(AggroRadiusRule.zone(distance: 1000, radius: radius) == .warnOrAttack)
        #expect(AggroRadiusRule.zone(distance: 100, radius: radius) == .attack)
        #expect(AggroRadiusRule.zone(distance: .nan, radius: radius) == .outside)
        let off = AggroRadius(warn: 0, warnOrAttack: 0, attack: 0)
        #expect(AggroRadiusRule.zone(distance: 0, radius: off) == .outside)
    }

    @Test func theAttackZoneAttacksAtOnceAndTheMiddleZoneAfterThreeWarnings() {
        let first = AggroRadiusRule.advance(AggroWatch(), zone: .attack, by: 0.1)
        #expect(first.outcome == .attacks)
        var watch = AggroWatch()
        for _ in 0 ..< 3 {
            let step = AggroRadiusRule.advance(watch, zone: .warnOrAttack, by: 5)
            #expect(step.outcome == .warns)
            watch = step.watch
        }
        #expect(watch.warnings == 3)
        #expect(AggroRadiusRule.advance(watch, zone: .warnOrAttack, by: 4).outcome == .waits)
        #expect(AggroRadiusRule.advance(watch, zone: .warnOrAttack, by: 5).outcome == .attacks)
    }

    @Test func aWarningCountsOnlyInTheMiddleZoneAndLeavingClearsTheWatch() {
        var watch = AggroWatch()
        for _ in 0 ..< 6 {
            let step = AggroRadiusRule.advance(watch, zone: .warn, by: 5)
            #expect(step.outcome == .warns)
            watch = step.watch
        }
        #expect(watch.warnings == 0)
        watch = AggroRadiusRule.advance(watch, zone: .warnOrAttack, by: 5).watch
        #expect(watch.warnings == 1)
        #expect(AggroRadiusRule.advance(watch, zone: .outside, by: 1).watch == AggroWatch())
    }

    /// A warning that the actor cannot give is tried again at each step, with no count.
    @Test func aWarningWaitsUntilTheActorFacesAndDetectsItsTarget() {
        var watch = AggroRadiusRule.advance(
            AggroWatch(), zone: .warnOrAttack, by: 5, faces: false
        ).watch
        #expect(watch.warnings == 0)
        #expect(AggroRadiusRule.advance(
            watch, zone: .warnOrAttack, by: 0.1, awareness: .noticed
        ).outcome == .waits)
        let step = AggroRadiusRule.advance(watch, zone: .warnOrAttack, by: 0.1)
        #expect(step.outcome == .warns)
        #expect(step.watch.warnings == 1)
        #expect(step.watch.timer == 0)
        // The attack needs no facing, but the target may not be in the outer ring alone.
        watch.warnings = 3
        #expect(AggroRadiusRule.advance(
            watch, zone: .warnOrAttack, by: 0.1, faces: false
        ).outcome == .attacks)
        #expect(AggroRadiusRule.advance(watch, zone: .warn, by: 0.1).outcome == .warns)
    }

    @Test func theLineNeedsTheActorToFaceItsTargetWithinTwentyDegrees() {
        let target = SIMD3<Float>(100, 0, 0)
        #expect(AggroRadiusRule.faces(target, from: .zero, yaw: 0))
        #expect(AggroRadiusRule.faces(target, from: .zero, yaw: 19 * .pi / 180))
        #expect(!AggroRadiusRule.faces(target, from: .zero, yaw: 21 * .pi / 180))
        #expect(!AggroRadiusRule.faces(target, from: .zero, yaw: .pi))
        #expect(AggroRadiusRule.faces(.zero, from: .zero, yaw: 2))
    }

    /// The actor at +X looks along -X at the player: it draws, says a line at each
    /// interval, and sheathes when the player leaves.
    @Test func aWarningActorDrawsSpeaksAndSheathesWhenTheTargetLeaves() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.actors = [CombatActorObservation(
            key: Fixture.opponent, feet: SIMD3(500, 0, 0), heading: -.pi / 2
        )]
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)

        Fixture.run(runtime, seconds: AggroRadiusRule.warnInterval + 0.5)
        #expect(world.raised.contains(CombatGraphNames.weapEquip))
        #expect(world.warningLines == [[Fixture.opponent, .player]])
        #expect(runtime.aggroWatches[Fixture.opponent]?.warnings == 1)
        #expect(runtime.aggroWatches[Fixture.opponent]?.target == .player)

        world.player = MeleeAttacker(key: .player, feet: SIMD3(-5000, 0, 0), facing: 0)
        Fixture.run(runtime, seconds: 0.5)
        #expect(runtime.aggroWatches.isEmpty)
        #expect(world.raised.contains(CombatGraphNames.unequip))
    }

    /// The switch keeps a warning from its start and does not stop one that runs.
    @Test func aRadiusThatIsOffStartsNoWarning() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        world.aggroRadii[Fixture.opponent] = AggroRadius(
            warn: 2048, warnOrAttack: 1024, attack: 256, isOn: false
        )
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches.isEmpty)
        world.aggroRadii[Fixture.opponent]?.isOn = true
        Fixture.run(runtime, seconds: 1)
        world.aggroRadii[Fixture.opponent]?.isOn = false
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches[Fixture.opponent]?.target == .player)
    }

    /// A fighting actor takes a stranger inside its Attack distance as one more target.
    @Test(arguments: [Float(200), 500])
    func aFighterTakesAStrangerInsideItsAttackDistance(distance: Float) {
        let (runtime, world) = Fixture.session(feet: SIMD3(distance, 0, 0))
        let foe = Fixture.second
        world.actors.append(CombatActorObservation(key: foe, feet: SIMD3(900, 0, 0), name: "Foe"))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        _ = runtime.groups.start(Fixture.opponent, against: foe)
        runtime.driveBehaviors(world: world)
        #expect(runtime.combatTargets(of: Fixture.opponent).contains(.player) == (distance < 256))
    }

    @Test func theWarningTimerSettingSpacesTheWarnings() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        runtime.tuning.warnings.warningSeconds = 1
        Fixture.run(runtime, seconds: 2.5)
        #expect(runtime.aggroWatches[Fixture.opponent]?.warnings == 2)
    }

    /// The actor keeps warning a target it lost for 5 s, and needs to notice a new one.
    @Test func aWarningEndsWhenTheTargetStaysUndetected() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        Fixture.run(runtime, seconds: 1)
        world.awareness[Fixture.opponent] = .unaware
        Fixture.run(runtime, seconds: AggroRadiusRule.forgetSeconds - 0.5)
        #expect(runtime.aggroWatches[Fixture.opponent] != nil)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches.isEmpty)
        #expect(world.raised.contains(CombatGraphNames.unequip))
    }

    @Test func anActorThatFacesAwayGivesAndCountsNoWarning() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.turnsActors = false
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        Fixture.run(runtime, seconds: AggroRadiusRule.warnInterval + 0.5)
        #expect(world.warningLines.isEmpty)
        #expect(runtime.aggroWatches[Fixture.opponent]?.warnings == 0)
    }

    /// Only Aggression 0 with Confidence 0 flees at once.
    @Test(arguments: [Float(0), 1])
    func onlyAnUnaggressiveCowardFleesAtOnce(aggression: Float) {
        let (runtime, world) = Fixture.session(feet: SIMD3(100, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        world.confidences[Fixture.opponent] = 0
        world.aggressions[Fixture.opponent] = aggression

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroFleers.contains(Fixture.opponent) == (aggression == 0))
        #expect((runtime.phase(of: Fixture.opponent) == .fleeing) == (aggression > 0))
    }

    /// A cowardly actor is provoked like any other, and its Confidence then makes it flee.
    @Test func aCowardlyActorFleesWhereAnotherWouldAttack() {
        let (runtime, world) = Fixture.session(feet: SIMD3(100, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        world.confidences[Fixture.opponent] = 0
        world.aggressions[Fixture.opponent] = 1

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.combatTarget(of: Fixture.opponent) == .player)
        #expect(runtime.phase(of: Fixture.opponent) == .fleeing)
    }

    @Test func aFrenzyOnEitherSideQualifiesAnyReaction() {
        let frenzied = AggroRadiusRule.frenzied
        for reaction in ActorReaction.allCases {
            let stranger = reaction == .neutral || reaction == .enemy
            #expect(AggroRadiusRule.qualifies(
                reaction: reaction, aggression: 2, targetAggression: 2
            ) == stranger)
            #expect(AggroRadiusRule.qualifies(
                reaction: reaction, aggression: frenzied, targetAggression: 0
            ))
            #expect(AggroRadiusRule.qualifies(
                reaction: reaction, aggression: 0, targetAggression: frenzied
            ))
        }
    }

    @Test func aFrenziedFriendWarnsThePlayer() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: .zero)
        world.reactions[Fixture.opponent] = .friend
        world.aggressions[Fixture.opponent] = AggroRadiusRule.frenzied
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroZone(of: Fixture.opponent) == .warnOrAttack)
    }

    /// The player is far away, but a teammate of the player stands near the actor.
    @Test func aTeammateOfThePlayerIsWarnedAndAttackedToo() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        let teammate = ReferenceKey.generated(2)
        world.actors.append(CombatActorObservation(key: teammate, feet: SIMD3(1000, 0, 0)))
        world.player = MeleeAttacker(key: .player, feet: SIMD3(-9000, 0, 0), facing: 0)
        runtime.command(teammate, by: .player)
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = .detected(at: SIMD3(1000, 0, 0))

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroWatches[Fixture.opponent]?.target == teammate)
        #expect(runtime.aggroZone(of: Fixture.opponent) == .warnOrAttack)
        #expect(runtime.aggroWatches[teammate] == nil)
        Fixture.run(runtime, seconds: AggroRadiusRule.warnInterval * 4)
        #expect(runtime.combatTarget(of: Fixture.opponent) == teammate)
    }

    @Test func aNeutralActorThatDetectsThePlayerNearbyWarnsThenAttacks() {
        let (runtime, world) = Fixture.session(feet: SIMD3(500, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius
        world.awareness[Fixture.opponent] = CombatAwareness(
            state: .detected, lastKnownPosition: nil
        )

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroZone(of: Fixture.opponent) == .warnOrAttack)
        #expect(runtime.hostility(of: Fixture.opponent) == .neutral)

        Fixture.run(runtime, seconds: AggroRadiusRule.warnInterval * 4)
        #expect(runtime.combatTarget(of: Fixture.opponent) == .player)
        #expect(runtime.aggroZone(of: Fixture.opponent) == nil)
    }

    @Test func aFriendOrAnActorThatDoesNotDetectThePlayerNeverWarns() {
        let (runtime, world) = Fixture.session(feet: SIMD3(100, 0, 0))
        world.aggroRadii[Fixture.opponent] = radius

        Fixture.run(runtime, seconds: 1)
        #expect(runtime.aggroZone(of: Fixture.opponent) == nil)

        world.awareness[Fixture.opponent] = CombatAwareness(
            state: .detected, lastKnownPosition: nil
        )
        world.reactions[Fixture.opponent] = .friend
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.hostility(of: Fixture.opponent) == .neutral)
        #expect(runtime.aggroZone(of: Fixture.opponent) == nil)
    }
}
