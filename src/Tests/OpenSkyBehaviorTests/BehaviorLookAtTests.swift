// `BSLookAtModifier`: how far a head reaches, how its bones share the turn, and how the
// turn eases (docs/skyrim/animation/head-tracking.md#the-reach-of-the-head).

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import simd
import Testing

struct BehaviorLookAtTests {
    /// A root, a neck, and a head at one point, so each turn is exact. The yaw of the root
    /// bone leaves the pose as root motion.
    private static let skeleton = BehaviorSkeleton(
        referencePose: Array(repeating: BehaviorFixture.bonePose(translation: .zero), count: 3),
        parentIndices: [-1, 0, 1]
    )

    private static func bone(_ index: Int, limit: Float) -> BSLookAtBoneData {
        BSLookAtBoneData(
            index: index, forwardAxisLS: SIMD4(0, 1, 0, 0), limitAngleDegrees: limit,
            onGain: 0, offGain: 0, enabled: true
        )
    }

    /// A graph that looks at `target` and writes whether it is out of reach to `outside`.
    private func graph(
        boneLimit: Float = 60, onGain: Float = 1, offGain: Float = 1, eyes: Bool = false
    ) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let bindings = table.add(BehaviorFixture.bindingSet([
            BehaviorBindingSpec("targetLocation", 0),
            BehaviorBindingSpec("targetOutsideLimits", 1),
            BehaviorBindingSpec("lookAtTarget", 2)
        ]), at: 0x90)
        let neck = Self.bone(1, limit: boneLimit)
        let head = Self.bone(2, limit: boneLimit)
        let modifier = table.add(BSLookAtModifier(
            modifier: BehaviorFixture.modifierHeader("look", bindingSet: bindings),
            lookAtTarget: true, bones: eyes ? [neck] : [neck, head], eyeBones: eyes ? [head] : [],
            limitAngleDegrees: 80, limitAngleThresholdDegrees: 20,
            continueLookOutsideOfLimit: false, onGain: onGain, offGain: offGain,
            useBoneGains: false, targetLocation: SIMD4(), targetOutsideLimits: false,
            targetOutOfLimitEvent: HKBEventProperty(id: -1, payload: nil),
            lookAtCamera: false, lookAtCameraX: 0, lookAtCameraY: 0, lookAtCameraZ: 0,
            unresolved: []
        ), at: 0x100)
        let root = table.add(
            BehaviorFixture.modifierGenerator("root", modifier: modifier, generator: nil), at: 0x110
        )
        return BehaviorGraphInstance(
            root: root,
            data: BehaviorFixture.graphData(variables: [
                BehaviorVariableSpec("target", .vector4, 0),
                BehaviorVariableSpec("outside", .bool, 0),
                BehaviorVariableSpec("tracks", .bool, 1)
            ]),
            source: table, skeleton: Self.skeleton, clips: EmptyBehaviorClipSource()
        )
    }

    /// The degrees to the left each bone turned after one frame of 1/30 s.
    private func look(_ graph: BehaviorGraphInstance, _ degrees: Float) -> [Float] {
        let angle = degrees * .pi / 180
        graph.setVariable(.quad(SIMD4(-sin(angle) * 100, cos(angle) * 100, 0, 0)), named: "target")
        return graph.update(deltaTime: 1 / 30).bones.dropFirst().map {
            let front = $0.rotation.act(SIMD3(0, 1, 0))
            return atan2(-front.x, front.y) * 180 / .pi
        }
    }

    private func isOutside(_ graph: BehaviorGraphInstance) -> Bool {
        graph.variable(named: "outside")?.boolValue == true
    }

    private func matches(_ turns: [Float], _ expected: [Float]) -> Bool {
        turns.count == expected.count && zip(turns, expected).allSatisfy { abs($0 - $1) < 0.05 }
    }

    @Test func theBonesShareTheTurn() {
        #expect(matches(look(graph(), 50), [25, 25]))
        #expect(matches(look(graph(), -50), [-25, -25]))
    }

    @Test func eachBoneStopsAtItsOwnLimit() {
        #expect(matches(look(graph(boneLimit: 15), 50), [15, 15]))
    }

    /// Between the limit and the limit plus the threshold the last answer stays, and the head
    /// turns no further than the limit.
    @Test func theReachHasAThreshold() {
        let graph = graph()
        #expect(matches(look(graph, 90), [40, 40]))
        #expect(!isOutside(graph))
        #expect(matches(look(graph, 110), [0, 0]))
        #expect(isOutside(graph))
        #expect(matches(look(graph, 90), [0, 0]))
        #expect(isOutside(graph))
        #expect(matches(look(graph, 70), [35, 35]))
        #expect(!isOutside(graph))
    }

    @Test func theTurnEasesInAndOut() {
        let graph = graph(onGain: 0.5, offGain: 0.25)
        #expect(matches(look(graph, 40), [10, 10]))
        #expect(matches(look(graph, 40), [15, 15]))
        graph.setVariable(.bool(false), named: "tracks")
        #expect(matches(look(graph, 40), [11.25, 11.25]))
    }

    /// The eyes aim at the target itself, after the head.
    @Test func anEyeTakesWhatTheHeadLeaves() {
        #expect(matches(look(graph(boneLimit: 30, eyes: true), 50), [30, 20]))
    }
}
