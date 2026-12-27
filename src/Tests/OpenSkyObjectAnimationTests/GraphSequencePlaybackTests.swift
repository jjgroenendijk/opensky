// A behaviour graph's sequence generator plays a mesh's controller sequence: the rig of
// a graph mesh poses the nodes its sequences move. Synthetic nodes only.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
@testable import OpenSkyObjectAnimation
import OpenSkyPlayer
@testable import OpenSkyRendering
import simd
import Testing

struct GraphSequencePlaybackTests {
    private static let animation = NIFNodeAnimation(
        nodes: [
            .init(name: "Root", parent: nil, rest: .identity),
            .init(name: "FanBlade", parent: 0, rest: .identity)
        ],
        controllers: []
    )

    private static let spin = NIFSequence(
        name: "AnimIdle",
        timing: ControllerTiming(cycle: .loop, frequency: 1, phase: 0, startTime: 0, stopTime: 2),
        textKeys: [],
        tracks: [NIFSequenceTrack(
            target: .node("fanblade"),
            channel: .transform(NIFTransformChannel(
                translation: SIMD3(0, 0, 7), rotation: nil, scale: nil, keys: nil
            ))
        )]
    )

    @Test func aGraphMeshRigPosesTheNodesItsSequencesMove() throws {
        let rig = try #require(
            NodeControllerRig(animation: Self.animation, lagOnly: true, sequences: [Self.spin])
        )
        #expect(rig.boneNodes == [1])
        #expect(rig.sequence(named: "animidle") != nil)
        #expect(NodeControllerRig(animation: Self.animation, lagOnly: true) == nil)
    }

    @Test func playingASequenceSetsItsNodesByName() {
        var animator = NIFNodeAnimator(animation: Self.animation)
        animator.play(Self.spin, after: 3)
        #expect(animator.locals[1].translation == SIMD3(0, 0, 7))
        #expect(animator.locals[0] == .identity)
    }

    private static func move(_ name: String, to channel: NIFTransformChannel) -> NIFSequence {
        NIFSequence(
            name: name, timing: spin.timing, textKeys: [],
            tracks: [NIFSequenceTrack(target: .node("FanBlade"), channel: .transform(channel))]
        )
    }

    /// The flame at half its length: one node of the long and the short sequence. Only the
    /// long one keys the scale, so it sets that part alone.
    @Test func sequencesThatPlayAtOnceShareANodeByWeight() {
        let long = Self.move("Long", to: NIFTransformChannel(
            translation: SIMD3(0, 800, 0), rotation: simd_quatf(angle: 0, axis: [0, 0, 1]),
            scale: 3, keys: nil
        ))
        let short = Self.move("Short", to: NIFTransformChannel(
            translation: SIMD3(0, 110, 0), rotation: simd_quatf(angle: 1, axis: [0, 0, 1]),
            scale: nil, keys: nil
        ))
        var animator: NIFNodeAnimator? = NIFNodeAnimator(animation: Self.animation)
        let rig = NodeControllerRig(
            animation: Self.animation, lagOnly: true, sequences: [long, short]
        )
        var clocks = MeshSequenceClocks()
        func play(_ length: Float) {
            clocks.play(
                [
                    PlayedSequence(name: "long", weight: length),
                    PlayedSequence(name: "short", weight: 1 - length)
                ],
                of: rig, on: &animator, deltaTime: 0.1
            )
        }
        play(0.5)
        #expect(animator?.locals[1].translation == SIMD3(0, 455, 0))
        #expect(animator?.locals[1].scale == 3)
        #expect(abs((animator?.locals[1].rotation.angle ?? 0) - 0.5) < 0.001)
        play(1)
        #expect(animator?.locals[1].translation == SIMD3(0, 800, 0))
    }

    /// Each running effect times its sequences on its own clocks.
    @Test @MainActor func aRunningEffectPlaysTheSequencesOfItsModel() throws {
        let nodes = try #require(
            NodeControllerRig(animation: Self.animation, lagOnly: true, sequences: [Self.spin])
        )
        let rig = try #require(EffectPoseRig(nodes: nodes, graph: nil))
        let running = EffectModelPoser.Running(
            path: "flame.nif", rig: rig,
            copy: EffectModelPoser.Copy(
                model: RenderModel(meshes: [], renderMaterials: []), skeleton: rig.skeleton,
                makePlayback: { SkinnedPosePlayback(skeleton: $0, pose: $1, models: [$2]) }
            )
        )
        #expect(running.animator?.locals[1] == .identity)
        running.clocks.play(
            [PlayedSequence(name: "AnimIdle")], of: rig.nodes, on: &running.animator,
            deltaTime: 0.1
        )
        #expect(running.animator?.locals[1].translation == SIMD3(0, 0, 7))
    }
}
