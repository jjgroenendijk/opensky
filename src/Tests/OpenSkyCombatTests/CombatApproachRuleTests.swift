// The pace of a fighter's approach by distance band (docs/skyrim/combat/approach.md).

import OpenSkyCombatInterface
import Testing

struct CombatApproachRuleTests {
    @Test func theStyleDifferencePicksTheRadii() {
        #expect(CombatApproachRule.radiusLevel(offensive: 1, defensive: 0) == 0)
        #expect(CombatApproachRule.radiusLevel(offensive: 0.5, defensive: 0.5) == 0.5)
        #expect(CombatApproachRule.radiusLevel(offensive: 0, defensive: 1) == 1)
        #expect(CombatApproachRule.radiusLevel(offensive: 0, defensive: 5) == 1)
        #expect(CombatApproachRule.radiusLevel(offensive: .nan, defensive: 0) == 0.5)
    }

    /// Reach 40, an inner radius of 50, and an outer one of 200, each with the reach added.
    private static func pace(
        _ distance: Float, slowdownDistance: Float = 96,
        _ edit: (inout CombatApproachFacts) -> Void = { _ in }
    ) -> CombatPace {
        var facts = CombatApproachFacts(
            distance: distance, reach: 40, radii: CombatAdvanceRadii(inner: 50, outer: 200),
            toTarget: SIMD2(distance, 0)
        )
        facts.speeds = CombatWalkRunSpeeds(walk: 100, run: 400)
        edit(&facts)
        return CombatApproachRule.pace(
            facts, slowdownDistance: slowdownDistance, settings: CombatAdvanceSettings()
        )
    }

    @Test func aFighterRunsBeyondTheOuterRadiusAndSlowsNearTheInnerOne() {
        #expect(Self.pace(300) == .run)
        #expect(Self.pace(180) == .fastWalk)
        #expect(Self.pace(146) == .fastWalk)
        #expect(abs(Self.pace(98).level - 1.165) < 0.001)
        #expect(Self.pace(50).level == 1)
        #expect(Self.pace(60, slowdownDistance: 0) == .fastWalk)
    }

    @Test func insideTheInnerRadiusThePaceFallsToHalfOfWalk() {
        #expect(Self.pace(25).level == 0.75)
        #expect(Self.pace(0).level == 0.5)
        #expect(Self.pace(25).brakesHard && Self.pace(98).brakesHard)
        #expect(!Self.pace(180).brakesHard)
    }

    @Test func aFighterSprintsFarFromItsTarget() {
        #expect(Self.pace(808) == .run)
        #expect(Self.pace(809) == .sprint)
        // A target that moves away has no stop range.
        #expect(Self.pace(300) { $0.targetVelocity = SIMD2(50, 0) } == .sprint)
        #expect(Self.pace(300) { $0.targetVelocity = SIMD2(-50, 0) } == .run)
    }

    @Test func aStaggeredTargetIsRunDownFromAnyDistance() {
        #expect(Self.pace(100) { $0.targetIsStaggered = true } == .run)
    }

    /// Fast walk is 199 units a second here, and a level holds 300.
    @Test func theTargetsRetreatAddsToTheMiddleBand() {
        let slow = Self.pace(180) { $0.targetVelocity = SIMD2(30, 500) }
        #expect(abs(slow.level - 1.43) < 0.001)
        #expect(!slow.sprints)
        #expect(Self.pace(180) { $0.targetVelocity = SIMD2(250, 0) } == .sprint)
    }

    @Test func theSlowBandKeepsUpWithARetreatingTarget() {
        let base = Self.pace(50) { $0.targetVelocity = SIMD2(250, 0) }
        #expect(abs(base.level - 1.5) < 0.001)
        // Moving off to the side of the target is within 135 degrees; straight away is not.
        #expect(Self.pace(50) { $0.actorVelocity = SIMD2(0, 90) }.level == 1)
        #expect(Self.pace(50) { $0.actorVelocity = SIMD2(-90, 0) }.level == 1.33)
    }

    @Test func aPaceStaysBetweenHalfOfWalkAndRun() {
        #expect(CombatPace(level: 5) == .run)
        #expect(CombatPace(level: 0.2).level == 0.5)
        #expect(CombatPace(level: .nan) == .walk)
        #expect(CombatPace.run.runs && !CombatPace.fastWalk.runs)
        #expect(abs(CombatPace.fastWalk.walkRunBlend - 0.33) < 0.001)
        #expect(CombatPace.walk.walkRunBlend == 0)
    }

    @Test func aSpeedAndItsLevelMatch() {
        let speeds = CombatWalkRunSpeeds(walk: 100, run: 400)
        #expect(speeds.speed(at: 0.5) == 50)
        #expect(speeds.speed(at: 1.5) == 250)
        #expect(speeds.level(of: 50) == 0.5)
        #expect(speeds.level(of: 250) == 1.5)
        #expect(speeds.level(of: 900) == 2)
        #expect(CombatWalkRunSpeeds(walk: 0, run: 0).level(of: 50) == 0)
    }

    /// A taller actor walks and runs faster by its scale.
    @Test func theSpeedsScaleWithTheActor() {
        let speeds = CombatWalkRunSpeeds(walk: 100, run: 400)
        #expect(speeds.scaled(by: 1.5) == CombatWalkRunSpeeds(walk: 150, run: 600))
    }
}

struct CombatAdvanceRadiiTests {
    private static func settings(offensive: Float, defensive: Float) -> CombatAdvanceSettings {
        var settings = CombatAdvanceSettings()
        settings.offensive = offensive
        settings.defensive = defensive
        return settings
    }

    private static func threatened() -> CombatAdvanceSituation {
        var situation = CombatAdvanceSituation()
        situation.secondsSinceDamaged = 2
        return situation
    }

    @Test func aDefensiveFighterKeepsItsDistanceOnlyWhileThreatened() {
        let settings = Self.settings(offensive: 0, defensive: 1)
        let wide = CombatAdvanceRadii(inner: 256, outer: 512)
        let middle = CombatAdvanceRadii(inner: 0, outer: 256)
        var situation = Self.threatened()
        #expect(settings.radii(situation) == wide)
        situation.reachDifference = 256
        #expect(settings.radii(situation) == wide)
        situation.reachDifference = 257
        #expect(settings.radii(situation) == middle)
        situation.reachDifference = 0
        situation.secondsSinceDamaged = 11
        #expect(settings.radii(situation) == middle)
        #expect(settings.radii(CombatAdvanceSituation()) == middle)
    }

    @Test func aStaggeredTargetDrawsADefensiveFighterIn() {
        var situation = Self.threatened()
        situation.targetIsStaggered = true
        #expect(Self.settings(offensive: 1, defensive: 1).radii(situation)
            == CombatAdvanceRadii(inner: 0, outer: 128))
    }

    @Test func aGroupLowersTheOffenseOfAStyleThatHoldsBack() {
        var settings = Self.settings(offensive: 1, defensive: 0.5)
        settings.groupOffensive = 0.5
        var situation = Self.threatened()
        #expect(settings.radii(situation).outer == 192)
        situation.groupSize = 2
        #expect(settings.radii(situation).outer == 256)
        // Eight fighters reach the least share, 0.1, which leaves x at 0.4.
        situation.groupSize = 8
        #expect(abs(settings.radii(situation).outer - 358.4) < 0.01)
        settings.groupOffensive = 1
        #expect(settings.radii(situation).outer == 192)
    }

    @Test func aReachWidensBothRadii() {
        #expect(CombatAdvanceRadii(inner: 0, outer: 128).adding(reach: 50)
            == CombatAdvanceRadii(inner: 50, outer: 178))
    }
}
