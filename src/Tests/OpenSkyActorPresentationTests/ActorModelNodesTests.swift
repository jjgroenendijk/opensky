// A skeleton model's node outside the Havok rig, such as a dragon's saddle, goes with the rig
// bone above it.

@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
import OpenSkyWorldInterface
import simd
import Testing

struct ActorModelNodesTests {
    private static func rest(_ x: Float, _ y: Float, _ z: Float) -> NIFNodeTransform {
        NIFNodeTransform(
            translation: SIMD3(x, y, z), rotation: NIFNodeTransform.identity.rotation, scale: 1
        )
    }

    private static let animation = NIFNodeAnimation(
        nodes: [
            .init(name: "Root", parent: nil, rest: .identity),
            .init(name: "Neck", parent: 0, rest: rest(0, 0, 100)),
            .init(name: nil, parent: 1, rest: rest(0, 5, 0)),
            .init(name: "Saddle", parent: 2, rest: rest(1, 0, 3)),
            .init(name: "Loose", parent: nil, rest: .identity),
            .init(name: "Lag", parent: 1, rest: .identity),
            .init(name: "BelowLag", parent: 5, rest: .identity)
        ],
        controllers: [lagController]
    )

    private static let lagController = NIFNodeAnimation.Controller(
        node: 5, typeName: "BSLagBoneController", isActive: true,
        timing: ControllerTiming(
            cycle: .loop, frequency: 1, phase: 0, startTime: 0, stopTime: 1
        ),
        motion: .lag(NIFLagBone(linearVelocity: 1, linearRotation: 1, maximumDistance: 15))
    )

    @Test func aNodeKeepsItsRestUnderTheNearestRigBone() {
        let nodes = ActorModelNodes(animation: Self.animation, rigBones: ["Root", "Neck"])
        #expect(nodes.node(named: "saddle") == .init(parent: "Neck", rest: Self.rest(1, 5, 3)))
        #expect(nodes.node(named: "Neck") == nil)
        #expect(nodes.node(named: "Loose") == nil)
        #expect(nodes.node(named: "Lag") == nil)
        #expect(nodes.node(named: "BelowLag") == nil)
    }

    @Test func thePlaybackPlacesTheNodeFromTheLivePose() throws {
        let clip = try BehaviorFixture.splineClip(boneIndex: 0)
        let playback = ActorAnimationPlayback(
            actor: FormID(0x600),
            clip: ActorAnimationClip(
                skeleton: BehaviorProjectFixture.rig, animation: clip.animation,
                binding: clip.binding
            ),
            models: [],
            modelNodes: ActorModelNodes(nodes: [
                "Saddle": .init(parent: "Root", rest: Self.rest(1, 2, 3)),
                "Lost": .init(parent: "No Such Bone", rest: .identity)
            ])
        )
        #expect(playback.hasBone(named: "saddle"))
        #expect(!playback.hasBone(named: "Wing"))
        let root = try #require(playback.nodeTransform(named: "Root", at: 0))
        let saddle = try #require(playback.nodeTransform(named: "SADDLE", at: 0))
        #expect(simd_distance(saddle.columns.3, root * SIMD4(1, 2, 3, 1)) < 1e-4)
        #expect(playback.nodeTransform(named: "Lost", at: 0) == nil)
        #expect(playback.nodeTransform(named: "Wing", at: 0) == nil)
    }
}

extension ActorModelNodesTests {
    /// A lag bone hangs from the nearest bone of the rig, unless the rig has it itself.
    @Test func aLagBoneHangsFromTheNearestRigBone() throws {
        let rig = try #require(ActorLagBoneRig(
            animation: Self.animation, rigBones: ["Root", "Neck"]
        ))
        #expect(rig.bones.map(\.name) == ["Lag"])
        #expect(rig.bones.map(\.parent) == ["Neck"])
        #expect(rig.bones.first?.lag.maximumDistance == 15)
        #expect(ActorLagBoneRig(
            animation: Self.animation, rigBones: ["Root", "Neck", "Lag"]
        ) == nil)
    }
}
