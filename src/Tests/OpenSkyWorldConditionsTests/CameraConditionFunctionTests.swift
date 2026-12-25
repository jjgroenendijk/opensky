// `GetVATSValue` reads the shot request and fails without one. The free-room and
// target-visible functions cast their rays at any time.

@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyWorldConditions
import simd
import Testing

struct CameraConditionFunctionTests {
    private static func isTrue(
        _ function: UInt16,
        _ parameter1: UInt32 = 0,
        _ parameter2: UInt32 = 0,
        camera: CameraConditionResolution
    ) throws -> ConditionOutcome {
        let condition = try ConditionEvaluatorFixture.condition(
            comparisonValue: Float(1).bitPattern,
            functionIndex: function,
            parameter1: parameter1,
            parameter2: parameter2
        )
        var context = ConditionContext()
        context.camera = camera
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return evaluator.evaluate(condition)
    }

    /// True when the function returns exactly `value`.
    private static func returns(
        _ function: UInt16, member parameter1: UInt32 = 0, value: Float,
        camera: CameraConditionResolution
    ) throws -> Bool {
        var context = ConditionContext()
        context.camera = camera
        let condition = try ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function, parameter1: parameter1
        )
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return evaluator.evaluate(condition).isTrue
    }

    private static var rangedShot: CameraConditionResolution {
        var camera = CameraConditionResolution()
        camera.isAvailable = true
        camera.action = 4
        camera.weaponType = 7
        camera.projectileType = 6
        camera.targetDistance = 900
        return camera
    }

    @Test func vatsValueComparesTheSelectedMember() throws {
        #expect(try Self.isTrue(407, 6, 4, camera: Self.rangedShot).isTrue)
        #expect(try !Self.isTrue(407, 6, 1, camera: Self.rangedShot).isTrue)
        #expect(try Self.isTrue(407, 15, 7, camera: Self.rangedShot).isTrue)
        #expect(try Self.isTrue(407, 18, 6, camera: Self.rangedShot).isTrue)
        #expect(try !Self.isTrue(407, 0, 0x12EB7, camera: Self.rangedShot).isTrue)
    }

    @Test func vatsValueRejectsAnUnknownMember() throws {
        let outcome = try Self.isTrue(407, 99, 0, camera: Self.rangedShot)
        #expect(outcome.failures == [.unresolvedParameter(407)])
    }

    @Test func theTargetDistanceIsAMember() throws {
        #expect(try Self.returns(407, member: 4, value: 900, camera: Self.rangedShot))
    }

    private static func roomReturns(
        _ function: UInt16, _ parameter1: UInt32 = 0, value: Float, context: ConditionContext
    ) throws -> ConditionOutcome {
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        return try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function, parameter1: parameter1
        ))
    }

    @MainActor
    @Test func theRoomFunctionsAnswerWithoutAKillCamera() throws {
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.subject = .player
        let target = ConditionEvaluatorFixture.targetFormID
        let targetKey = ConditionEvaluatorFixture.key(target)
        context.cameraRoom.freeRoom = { _, side in Float(side.rawValue) * 100 }
        context.cameraRoom.targetVisibleRoom = { _, seen, side in
            seen == targetKey && side == .left ? 192 : 0
        }
        for (function, value) in [(515, 0), (516, 100), (517, 200), (518, 300)] {
            #expect(try Self.roomReturns(
                UInt16(function), value: Float(value), context: context
            ).isTrue)
        }
        #expect(try Self.roomReturns(523, target, value: 192, context: context).isTrue)
        #expect(try Self.roomReturns(522, target, value: 0, context: context).isTrue)
        context.target = targetKey
        #expect(try Self.roomReturns(523, value: 192, context: context).isTrue)
        context.target = nil
        #expect(try Self.roomReturns(523, value: 0, context: context).isTrue)
    }

    /// The placed subject is a REFR, so it has no eyes to see from.
    @MainActor
    @Test(arguments: [UInt16(522), 523])
    func anObjectSeesNoTarget(function: UInt16) throws {
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.cameraRoom.targetVisibleRoom = { _, _, _ in 192 }
        let target = ConditionEvaluatorFixture.targetFormID
        #expect(try Self.roomReturns(function, target, value: 0, context: context).isTrue)
        context.subject = .player
        #expect(try Self.roomReturns(function, target, value: 192, context: context).isTrue)
    }

    @Test func firstPersonReadsThePlayersView() throws {
        var context = ConditionContext()
        #expect(try Self.roomReturns(391, value: 0, context: context)
            .failures == [.unavailableData(.camera)])
        context.cameraRoom.playerIsFirstPerson = true
        #expect(try Self.roomReturns(391, value: 1, context: context).isTrue)
    }

    @Test(arguments: [Float(0), 1])
    func vatsValueIsFalseWithoutAKillCamera(value: Float) throws {
        let outcome = try Self.roomReturns(407, 6, value: value, context: ConditionContext())
        #expect(outcome.failures == [.unavailableData(.camera)])
    }
}

struct CameraRoomRuleTests {
    private static func room(
        _ look: (_ spot: SIMD3<Float>, _ length: Float) -> CameraRoomRule.Look
    ) -> Float {
        CameraRoomRule.visibleRoom(from: .zero, to: [1000, 0, 0], along: [0, -1, 0]) {
            look($0, $2)
        }
    }

    @Test func sidesFollowTheHeading() {
        #expect(simd_distance(CameraRoomRule.direction(of: .front, yaw: 0), [1, 0, 0]) < 1e-5)
        #expect(simd_distance(CameraRoomRule.direction(of: .right, yaw: 0), [0, -1, 0]) < 1e-5)
        #expect(simd_distance(CameraRoomRule.direction(of: .left, yaw: 0), [0, 1, 0]) < 1e-5)
        #expect(
            simd_distance(CameraRoomRule.direction(of: .back, yaw: .pi / 2), [0, -1, 0]) < 1e-5
        )
    }

    @Test func theAnswerIsTheLastClearSpot() {
        #expect(Self.room { _, _ in .init() } == 320)
        #expect(Self.room { spot, _ in .init(world: spot.y < -150 ? 10 : nil) } == 128)
        #expect(Self.room { _, _ in .init(world: 10) } == 0)
    }

    @Test func aThingNearTheTargetDoesNotCount() {
        #expect(Self.room { _, length in .init(world: length * 0.9) } == 320)
        #expect(Self.room { _, length in .init(world: length * 0.8) } == 0)
    }

    @Test func anActorBlocksOnlyFromNear() {
        #expect(Self.room { _, _ in .init(actor: 300) } == 320)
        #expect(Self.room { _, _ in .init(actor: 200) } == 0)
    }
}
