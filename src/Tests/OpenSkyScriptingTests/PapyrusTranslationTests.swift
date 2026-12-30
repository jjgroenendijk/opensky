// The pure move behind `TranslateTo` and the spline moves: the curve, its height rule, the
// speed along it, both ways to turn, and the moments of the two events.

import Foundation
@testable import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyWorldState
import simd
import Testing

struct PapyrusTranslationTests {
    private static let frame: Float = 1 / 60

    private static func move(
        to target: SIMD3<Float> = SIMD3(1000, 0, 0), rotation: SIMD3<Float> = .zero,
        speed: Float = 100, cap: Float = 0
    ) throws -> PapyrusTranslation {
        try #require(PapyrusTranslation(SavedTranslation(
            from: .init(position: .zero, rotation: .zero),
            to: .init(position: target, rotation: rotation), speed: speed, maxRotationSpeed: cap
        )))
    }

    private static func spline(
        to target: SIMD3<Float>, tangents: (SIMD3<Float>, SIMD3<Float>),
        rotation: SIMD3<Float> = .zero, cap: Float = 0
    ) throws -> PapyrusTranslation {
        try #require(PapyrusTranslation(SavedTranslation(
            from: .init(position: .zero, tangent: tangents.0, rotation: .zero),
            to: .init(position: target, tangent: tangents.1, rotation: rotation),
            turning: .facesPath, speed: 100, maxRotationSpeed: cap
        )))
    }

    /// Runs to `complete`, and gives the frame of each event.
    private static func run(
        _ move: inout PapyrusTranslation, limit: Int = 5000
    ) -> (almost: Int?, complete: Int?) {
        var almost: Int?
        for index in 1 ... limit {
            let events = move.advance(by: frame)
            if events.contains(.almostComplete) {
                almost = index
            }
            if events.contains(.complete) {
                return (almost, index)
            }
        }
        return (almost, nil)
    }

    @Test func aStraightMoveKeepsItsSpeedAndSendsItsEventsLikeThePage() throws {
        var move = try Self.move()
        for _ in 0 ..< 60 {
            #expect(move.advance(by: Self.frame).isEmpty)
        }
        #expect(abs(move.position.x - 100) < 10)
        #expect(move.position.y == 0)
        var whole = try Self.move()
        let events = Self.run(&whole)
        // 97.2 % of the way, and the whole way, each step within 10 % of its length.
        #expect(abs(Float(events.almost ?? 0) * Self.frame - 9.7) < 1)
        #expect(abs(Float(events.complete ?? 0) * Self.frame - 10) < 1)
        #expect(whole.position == SIMD3(1000, 0, 0))
    }

    @Test func eachStepIsWithinATenthOfItsLength() throws {
        var move = try Self.spline(
            to: SIMD3(0, 1000, 0), tangents: (SIMD3(2000, 0, 0), SIMD3(-2000, 0, 0))
        )
        var last = move.position
        for _ in 0 ..< 300 {
            _ = move.advance(by: Self.frame)
            let step = simd_distance(move.position, last)
            #expect(step > 1.49 && step < 1.84)
            last = move.position
        }
        #expect(move.position.x > 100)
    }

    @Test func theHeightGoesWithTheFlatShareEvenBehindTheStart() throws {
        // The tangent leads away from the target first, so the share is below 0.
        var move = try Self.spline(
            to: SIMD3(0, 100, 50), tangents: (SIMD3(0, -1000, 300), .zero)
        )
        for _ in 0 ..< 10 {
            _ = move.advance(by: Self.frame)
        }
        #expect(move.position.y < -10)
        #expect(abs(move.position.z - move.position.y / 2) < 0.01)
    }

    @Test func aVerticalMoveFollowsTheCurveInItsHeight() throws {
        var move = try Self.move(to: SIMD3(0, 0, 100))
        _ = move.advance(by: 0.5)
        #expect(abs(move.position.z - 50) < 5.1)
    }

    @Test func aMoveWithoutSpeedCreeps() throws {
        for speed in [Float(0), -20] {
            var move = try Self.move(speed: speed)
            _ = move.advance(by: Self.frame)
            #expect(move.position.x > 0.04 && move.position.x < 0.06)
        }
    }

    @Test func aMoveToItsStartEndsAtOnce() throws {
        var move = try Self.move(to: .zero)
        #expect(move.advance(by: Self.frame) == [.almostComplete, .complete])
        var spline = try Self.spline(
            to: .zero, tangents: (SIMD3(0, 50, 0), SIMD3(0, 50, 0))
        )
        #expect(spline.advance(by: Self.frame).contains(.complete))
    }

    @Test func aStraightMoveTurnsWithTheDistance() throws {
        var move = try Self.move(rotation: SIMD3(0, 0, 1))
        for _ in 0 ..< 240 {
            _ = move.advance(by: Self.frame)
        }
        #expect(abs(move.rotation.z - move.position.x / 1000) < 0.001)
    }

    @Test func turnsTheShortWayAround() throws {
        var move = try #require(PapyrusTranslation(SavedTranslation(
            from: .init(position: .zero, rotation: SIMD3(0, 0, 3)),
            to: .init(position: SIMD3(100, 0, 0), rotation: SIMD3(0, 0, -3)), speed: 100
        )))
        _ = move.advance(by: 0.5)
        #expect(move.rotation.z > 3)
    }

    @Test func aSplineFacesItsPathAndTakesTheTargetRotationAtTheEnd() throws {
        var move = try Self.spline(
            to: SIMD3(300, 300, 0), tangents: (SIMD3(0, 400, 0), SIMD3(400, 0, 0)),
            rotation: SIMD3(0, 0, -1)
        )
        for _ in 0 ..< 100 {
            _ = move.advance(by: Self.frame)
        }
        let before = move.position
        let forward = PapyrusTranslation.forward(of: move.rotation)
        _ = move.advance(by: Self.frame)
        #expect(simd_dot(simd_normalize(move.position - before), forward) > 0.999)
        #expect(move.rotation.y == 0)
        _ = Self.run(&move)
        #expect(move.rotation == SIMD3(0, 0, -1))
    }

    @Test func aSplineLooksUpAlongAClimb() throws {
        var move = try Self.spline(to: SIMD3(0, 100, 100), tangents: (.zero, .zero))
        _ = move.advance(by: 0.5)
        #expect(abs(PapyrusTranslation.forward(of: move.rotation).z - Float(0.5).squareRoot()) <
            0.001)
    }

    /// The table of the page: heading, slope, then the three angles.
    @Test(arguments: [
        SIMD8<Float>(90, 30, 0, 30, 90, 0, 0, 0), SIMD8(0, 30, -30, 0, 0, 0, 0, 0),
        SIMD8(180, 30, 30, 0, 180, 0, 0, 0), SIMD8(45, 30, -22.2, 20.7, 40.9, 0, 0, 0)
    ])
    func theAnglesPointTheObjectAlongItsWay(row: SIMD8<Float>) {
        let (heading, slope) = (row[0] * .pi / 180, row[1] * .pi / 180)
        let way = SIMD3(cos(slope) * sin(heading), cos(slope) * cos(heading), sin(slope))
        let angles = PapyrusTranslation.facing(along: way * 7)
        let turn = PapyrusTranslation.shortTurn(
            from: angles, to: SIMD3(row[2], row[3], row[4]) * .pi / 180
        )
        #expect(simd_length(turn) < 0.002)
        #expect(simd_distance(PapyrusTranslation.forward(of: angles), way) < 1e-5)
        #expect(PapyrusTranslation.facing(along: SIMD3(0, 0, 5)) == .zero)
    }

    /// The X tilt turns about the axis the object points along, so it gives no slope.
    @Test func theForwardAxisFollowsAllThreeAngles() {
        let east = PapyrusTranslation.forward(of: SIMD3(-.pi / 6, 0, .pi / 2))
        #expect(simd_distance(east, SIMD3(1, 0, 0)) < 1e-5)
        let (x, y, z) = (Float(0.3), Float(-0.7), Float(2.1))
        let expected = SIMD3(
            cos(y) * sin(z), cos(x) * cos(z) + sin(x) * sin(y) * sin(z),
            -sin(x) * cos(z) + cos(x) * sin(y) * sin(z)
        )
        #expect(simd_distance(PapyrusTranslation.forward(of: SIMD3(x, y, z)), expected) < 1e-5)
    }

    /// Only a straight move keeps the short way round to its target.
    @Test func aSplineKeepsItsTargetAnglesAsGiven() throws {
        let start = ReferenceTransformOverride(
            position: .zero, rotation: SIMD3(0, 0, 3), scale: 1
        )
        var request = ScriptedMoveRequest(
            position: SIMD3(100, 0, 0), rotation: SIMD3(0, 0, -3), speed: 10
        )
        #expect(try #require(request.move(from: start)).saved.target.rotation.z > 3)
        request.tangent = 50
        #expect(try #require(request.move(from: start)).saved.target.rotation.z == -3)
    }

    @Test func aCapKeepsTurningAfterTheArrival() throws {
        // The page's example: 60 degrees left at 30 a second take 2 more seconds.
        var move = try Self.move(
            to: SIMD3(1, 0, 0), rotation: SIMD3(0, 0, .pi / 3), cap: .pi / 6
        )
        let events = Self.run(&move)
        #expect(abs((events.complete ?? 0) - 120) <= 1)
        #expect(move.rotation.z == .pi / 3)
        #expect((events.almost ?? 100) < 3)
    }

    @Test func anotherCallsTurnIsUndoneWithinTheCap() throws {
        var free = try Self.move()
        free.turn(to: SIMD3(0, 0, 1))
        _ = free.advance(by: Self.frame)
        #expect(free.rotation == .zero)
        var capped = try Self.move(cap: 0.6)
        capped.turn(to: SIMD3(0, 0, 1))
        _ = capped.advance(by: Self.frame)
        #expect(abs(capped.rotation.z - 0.99) < 0.0001)
    }

    @Test func velocitiesAreTheChangeOfTheLastUpdate() throws {
        var move = try Self.move(speed: 200)
        _ = move.advance(by: Self.frame)
        #expect(move.velocity.x > 179 && move.velocity.x < 221)
        #expect(move.angularVelocity == .zero)
        var turning = try Self.move(to: .zero, rotation: SIMD3(0, 0, 1), cap: 0.6)
        _ = turning.advance(by: Self.frame)
        #expect(turning.velocity == .zero)
        // A heading turns clockwise seen from above.
        #expect(abs(turning.angularVelocity.z + 0.6) < 0.01)
        var still = try Self.move(speed: 0)
        _ = still.advance(by: Self.frame)
        #expect(still.velocity == .zero)
    }

    @Test func aSavedMoveGoesOnAtTheSamePlace() throws {
        var move = try Self.move(rotation: SIMD3(0, 0, 1), cap: 0.05)
        _ = move.advance(by: 0.5)
        var restored = try #require(PapyrusTranslation(move.saved))
        #expect(restored.saved == move.saved)
        #expect(restored.advance(by: 0.5) == move.advance(by: 0.5))
        #expect(restored.position == move.position)
    }

    @Test func aBrokenRequestIsRefused() {
        #expect(PapyrusTranslation(SavedTranslation(
            from: .init(position: .zero, rotation: .zero),
            to: .init(position: SIMD3(.nan, 0, 0), rotation: .zero), speed: 1
        )) == nil)
    }

    @Test func noTimeMovesNothing() throws {
        var move = try Self.move()
        #expect(move.advance(by: 0).isEmpty)
        #expect(move.position == .zero)
    }
}
