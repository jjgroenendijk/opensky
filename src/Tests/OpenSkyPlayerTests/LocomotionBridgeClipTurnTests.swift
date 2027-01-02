// A clip that drives the player also turns the body, by the graph of the view in use.

import Foundation
import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct LocomotionBridgeClipTurnTests {
    /// A graph whose clip travels and turns the root, in radians to the left.
    private static func graph(
        turn: Float, drivenBy flag: String = GraphMotionDrive.animationDriven
    ) throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip(
            boneIndex: 0, carriesExtractedMotion: true, turn: turn
        )
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("turn", animationName: "turn"), at: 0x10
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(
                variables: [BehaviorVariableSpec(flag, .bool, 1)], events: []
            ),
            clips: BehaviorClipTable(byName: ["turn": clip])
        )
    }

    private static func heading(of bridge: LocomotionBridge, steps: Int) -> Float {
        var camera = LocomotionBridgeTests.camera()
        var controller = WalkController(cameraPosition: camera.position)
        controller.isGrounded = true
        LocomotionBridgeTests.advance(
            &controller, camera: &camera, bridge: bridge, steps: steps
        )
        return camera.yaw
    }

    @Test(arguments: [GraphMotionDrive.animationDriven, GraphMotionDrive.allowRotation])
    func theClipTurnsTheBody(flag: String) throws {
        let bridge = try LocomotionBridge(
            configuration: .synthetic, graph: Self.graph(turn: 1, drivenBy: flag)
        )
        #expect(Self.heading(of: bridge, steps: 30) > 0.05)
        #expect(bridge.viewDrive.dropsOtherTurns == (flag == GraphMotionDrive.animationDriven))
    }

    @Test func theViewInUsePicksTheClip() throws {
        for isThirdPerson in [true, false] {
            let bridge = try LocomotionBridge(
                configuration: .synthetic, graph: Self.graph(turn: 1)
            )
            try bridge.attachFirstPerson(graph: Self.graph(turn: -1))
            bridge.isThirdPerson = isThirdPerson
            let heading = Self.heading(of: bridge, steps: 30)
            #expect((heading > 0) == isThirdPerson)
            #expect(heading != 0)
        }
    }

    @Test func theTravelGrowsWithTheScale() throws {
        let travel = try [Float(1), 2].map { scale in
            let bridge = try LocomotionBridge(
                configuration: .synthetic, graph: Self.graph(turn: 0)
            )
            bridge.actorScale = scale
            return simd_length(
                bridge.plan(LocomotionBridgeTests.state()).horizontalDisplacement
            )
        }
        #expect(travel[0] > 0)
        #expect(abs(travel[1] - travel[0] * 2) < 1e-3)
    }
}
