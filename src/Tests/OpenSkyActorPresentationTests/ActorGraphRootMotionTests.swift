// A graph's root motion moves an actor only while the graph is animation-driven.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyWorldInterface
import simd
import Testing

struct ActorGraphRootMotionTests {
    private static func motion(forward: Float, turn: Float = 0) -> BehaviorRootMotion {
        BehaviorRootMotion(
            translation: SIMD3(0, forward, 0),
            rotation: simd_quatf(angle: turn, axis: SIMD3(0, 0, 1)),
            isExtracted: true
        )
    }

    @Test func aMotionDrivenGraphLeavesTheActorToItsMover() {
        let step = ActorGraphRootMotion.step(
            Self.motion(forward: 10), variables: { _ in false }, heading: 0, scale: 1
        )
        #expect(step == nil)
    }

    @Test func anAnimationDrivenGraphMovesAlongTheHeadingAndTurns() throws {
        let step = try #require(ActorGraphRootMotion.step(
            Self.motion(forward: 10, turn: .pi / 2),
            variables: { $0 == GraphMotionDrive.animationDriven },
            heading: .pi / 2, scale: 2
        ))
        #expect(simd_distance(step.displacement, SIMD2(20, 0)) < 0.001)
        #expect(abs(step.headingTurn + .pi / 2) < 0.001)
    }

    @Test func allowRotationStillAddsTheTurnOfTheClip() throws {
        let step = try #require(ActorGraphRootMotion.step(
            Self.motion(forward: 10, turn: 1),
            variables: { $0 == GraphMotionDrive.allowRotation }, heading: 0, scale: 1
        ))
        #expect(abs(step.headingTurn + 1) < 0.001)
        #expect(simd_distance(step.displacement, SIMD2(0, 10)) < 0.001)
    }

    /// The whole travel keeps the vertical part and turns the local axes to the heading,
    /// whatever drives the actor; a motion that is not extracted travels nowhere.
    @Test func theWholeTravelKeepsTheRiseAndFollowsTheHeading() {
        var motion = Self.motion(forward: 10, turn: 0.5)
        motion.translation.z = 3
        let travel = ActorGraphRootMotion.travel(motion, heading: .pi / 2, scale: 2)
        #expect(simd_distance(travel.displacement, SIMD3(20, 0, 6)) < 0.001)
        #expect(abs(travel.yawTurn) > 0.4)
        motion.isExtracted = false
        #expect(ActorGraphRootMotion.travel(motion, heading: 0, scale: 1) == .zero)
        #expect(ActorGraphRootMotion.travel(nil, heading: 0, scale: 1) == .zero)
    }
}
