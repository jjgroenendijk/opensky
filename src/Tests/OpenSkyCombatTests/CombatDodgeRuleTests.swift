// The scores of a dodge and the side it takes (docs/skyrim/ai/danger-avoidance.md#dodging).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

struct CombatDodgeRuleTests {
    private static let speeds = CombatSideSpeeds(left: 370, right: 370)

    /// Stands at the origin, looks along +X, and is 40 units wide.
    private static func rule(
        _ threats: [DangerThreat], feet: SIMD3<Float> = .zero, health: Float = 100
    ) -> CombatDodgeRule {
        CombatDodgeRule(
            threats: threats,
            body: DangerBody(key: .generated(1), feet: feet, yaw: 0, radius: 20, height: 128),
            health: health, settings: .vanilla
        )
    }

    /// An arrow that reaches the origin after `seconds`.
    private static func arrow(
        _ id: Int, in seconds: Float, y: Float = 0, damage: Float = 40, radius: Float = 4
    ) -> DangerThreat {
        DangerThreat(
            id: .shot(id), source: .generated(2), position: SIMD3(1000 * seconds, y, 64),
            velocity: SIMD3(-1000, 0, 0), damage: damage, radius: radius
        )
    }

    @Test func theListHoldsTheWorstThreatFirst() {
        let rule = Self.rule([
            Self.arrow(1, in: 0.4, damage: 10), Self.arrow(2, in: 0.6, damage: 30),
            Self.arrow(3, in: 1.5, damage: 90)
        ])
        let list = rule.listed(on: .standing(at: .zero, seconds: DangerSettings.listSeconds))
        #expect(list.map(\.id) == [.shot(2), .shot(1)])
        #expect(rule.score(of: list) == 0.4)
        #expect(Self.rule([], health: 0).score(of: list) == 0)
    }

    /// The three examples of the page.
    @Test func aDodgeNeedsDangerThatIsStillAway() {
        let near = Self.arrow(1, in: 0.1)
        let far = Self.arrow(2, in: 0.6)
        #expect(!Self.rule([near]).hasTime(first: 0.4, isMoving: false))
        #expect(Self.rule([far]).hasTime(first: 0.4, isMoving: false))
        #expect(Self.rule([near, far]).hasTime(first: 0.8, isMoving: false))
        let between = Self.arrow(3, in: 0.25)
        #expect(Self.rule([between]).hasTime(first: 0.4, isMoving: false))
        #expect(!Self.rule([between]).hasTime(first: 0.4, isMoving: true))
    }

    /// The page's example: 4 + 16 - 5 + 40 + 64 on the own side, and 10 more on the other.
    @Test func theStepLeavesTheLineOnTheOwnSideFirst() throws {
        // The arrow flies along -X, so a body at a lower y stands to the left of its line.
        let threat = Self.arrow(1, in: 1, y: 25)
        let ways = Self.rule([threat]).ways(from: threat, speeds: Self.speeds, coin: false)
        let own = try #require(ways.first)
        let other = try #require(ways.last)
        #expect(own.isLeft && !other.isLeft)
        // 25 units off the line, so the own side is no random pick.
        #expect(abs(own.length - 99) < 0.01)
        #expect(abs(other.length - 149) < 0.01)
        #expect(own.end.y < 0 && other.end.y > 0)
        #expect(abs(own.end.x) < 0.001)
    }

    @Test func nearTheLineTheCoinPicksTheSide() throws {
        let threat = Self.arrow(1, in: 1, y: 5)
        for coin in [true, false] {
            let ways = Self.rule([threat]).ways(from: threat, speeds: Self.speeds, coin: coin)
            #expect(ways.map(\.isLeft) == [coin, !coin])
            let left = try #require(ways.first { $0.isLeft })
            #expect(abs(left.length - 119) < 0.01)
            let right = try #require(ways.first { !$0.isLeft })
            #expect(abs(right.length - 129) < 0.01)
        }
    }

    /// The body faces the arrow, so the left of the arrow's line is its own right.
    @Test func eachSideHasTheSpeedOfThatSide() {
        let threat = Self.arrow(1, in: 1)
        let ways = Self.rule([threat]).ways(
            from: threat, speeds: CombatSideSpeeds(left: 100, right: 200), coin: true
        )
        #expect(ways.map(\.speed) == [200, 100])
        var falling = threat
        falling.velocity = SIMD3(0, 0, -100)
        #expect(Self.rule([falling]).ways(from: falling, speeds: Self.speeds, coin: true).isEmpty)
    }

    @Test func aSafeSideIsTakenAtOnce() {
        let threat = Self.arrow(1, in: 0.6)
        let rule = Self.rule([threat])
        let ways = rule.ways(from: threat, speeds: Self.speeds, coin: true)
        var asked = 0
        let way = rule.choice(of: ways, first: 0.4) { _ in
            asked += 1
            return true
        }
        #expect(way == ways.first)
        #expect(asked == 1)
        #expect(rule.choice(of: ways, first: 0.4) { !$0.isLeft } == ways.last)
        #expect(rule.choice(of: ways, first: 0.4) { _ in false } == nil)
    }

    /// Other arrows wait for the fighter at both ends. The lower total wins, up to half of the
    /// first score.
    @Test func theLowerTotalWins() throws {
        let threat = Self.arrow(1, in: 0.6, damage: 80)
        let left = Self.arrow(2, in: 1.5, y: -124, damage: 30)
        let right = Self.arrow(3, in: 1.5, y: 124, damage: 10)
        let rule = Self.rule([threat, left, right])
        let ways = rule.ways(from: threat, speeds: Self.speeds, coin: true)
        #expect(try abs(rule.total(of: #require(ways.first)) - 0.3) < 0.001)
        #expect(rule.choice(of: ways, first: 0.8) { _ in true } == ways.last)
        #expect(rule.choice(of: ways, first: 0.8) { $0.isLeft } == ways.first)
        #expect(rule.choice(of: ways, first: 0.5) { $0.isLeft } == nil)
    }

    /// An arrow that crosses the end before the fighter arrives still counts.
    @Test func theThreatsStartFromNowInBothParts() throws {
        let threat = Self.arrow(1, in: 0.6)
        let early = Self.arrow(2, in: 0.1, y: -124, damage: 30)
        let rule = Self.rule([threat, early])
        let way = try #require(
            rule.ways(from: threat, speeds: Self.speeds, coin: true).first
        )
        #expect(abs(rule.total(of: way) - 0.3) < 0.001)
    }

    @Test func theOtherActorsAreExpectedAheadOfTime() {
        var way = CombatDodgeRule.Way(end: .zero, length: 119, isLeft: true, speed: 100)
        #expect(abs(way.bystanderSeconds(buffer: 64) - 119.0 / 55) < 0.001)
        way.length = 65
        #expect(way.bystanderSeconds(buffer: 64) == 10)
        way.length = 60
        #expect(way.bystanderSeconds(buffer: 64) == 10)
    }

    @Test func theListIsMadeAgainOnATimer() {
        var state = CombatDodgeState()
        let threats = [Self.arrow(1, in: 1)]
        #expect(state.looks(at: [], now: 0))
        state.lookedAt = 0
        #expect(!state.looks(at: threats, now: 0.1))
        #expect(state.looks(at: threats, now: 0.125))
        state.known = [.shot(1)]
        #expect(!state.looks(at: threats, now: 0.2))
        #expect(state.looks(at: threats, now: 0.25))
    }

    @Test func theChanceIsTheStylesOwnValueAtTheGameSettings() {
        #expect(DangerSettings.vanilla.chance(style: 0.2) == 0.2)
    }
}
