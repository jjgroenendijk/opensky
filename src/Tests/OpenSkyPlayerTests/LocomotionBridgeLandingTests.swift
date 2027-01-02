// The bridge after a landing: the graph stands when its landing clip ends, and a
// player who still moves must start its walk or run again.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

extension LocomotionBridgeTests {
    /// The idles under each action pick the event; a refused action raises nothing.
    @Test @MainActor
    func aStepRaisesTheEventsItsActionsPick() {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let bridge = LocomotionBridge(configuration: .synthetic, graph: Self.graph())
        var tried: [LocomotionAction] = []
        bridge.pickEvent = { action, _ in
            tried.append(action)
            return action == .moveStart ? LocomotionGraphNames.swimStop : nil
        }
        Self.settle(&controller, camera: &camera, bridge: bridge)
        bridge.updateStatus { $0.raisedEvents = [] }
        bridge.acceptFrame(CameraInput(moveForward: 1, jump: true, dt: Self.step))
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        #expect(tried == [.jump, .moveStart])
        #expect(controller.isGrounded, "a refused jump gives no height")
        #expect(bridge.status.raisedEvents == [LocomotionGraphNames.swimStop])
    }

    /// The landing hears the speed of the last step in the air, and no start of a movement.
    @Test
    func aLandingWritesItsSpeedAndNoMoveStart() {
        let bridge = LocomotionBridge(configuration: .synthetic, graph: Self.graph(declaring: [
            BehaviorVariableSpec(LocomotionGraphNames.velocityZ, .real, 0)
        ]))
        bridge.intent = LocomotionIntent(moveForward: 1)
        _ = bridge.plan(Self.state())
        bridge.updateStatus { $0.raisedEvents = [] }
        for (speed, grounded) in [(Float(-300), false), (-600, false), (0, true)] {
            _ = bridge.plan(LocomotionStepState(
                feetPosition: .zero, verticalVelocity: speed, isGrounded: grounded, yaw: 0,
                dt: Self.step
            ))
        }
        #expect(bridge.realVariable(named: LocomotionGraphNames.velocityZ) == -600)
        #expect(
            bridge.status.raisedEvents
                == [LocomotionGraphNames.jumpFall, LocomotionGraphNames.jumpLand]
        )
    }

    /// The input must point forward and less than half to the side.
    @Test
    func aSprintNeedsForwardInput() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        for (forward, side, sprints) in [
            (Float(1), Float(0), true),
            (1, 0.6, false),
            (0, 1, false)
        ] {
            bridge.intent = .still
            bridge.intent = LocomotionIntent(moveForward: forward, moveRight: side, sprint: true)
            _ = bridge.plan(Self.state())
            #expect((bridge.status.gait == .sprint) == sprints)
        }
    }
}

extension LocomotionBridgeTests {
    /// A kill move's victim half places the player by its clip. A gap under the feet
    /// then is no fall, which would pull the graph out of the paired state.
    @Test(arguments: [false, true])
    func aSyncedGraphHearsNoFall(synced: Bool) {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let graph = Self.graph(declaring: [
            BehaviorVariableSpec(LocomotionGraphNames.isSynced, .bool, synced ? 1 : 0)
        ])
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        Self.settle(&controller, camera: &camera, bridge: bridge)
        bridge.updateStatus { $0.raisedEvents = [] }
        camera.position.z += 200
        controller = WalkController(cameraPosition: camera.position)
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 2)
        #expect(Self.raised(bridge, LocomotionGraphNames.jumpFall) == (synced ? 0 : 1))
    }

    /// The game refuses the Jump action too while the player is synced.
    @Test(arguments: [false, true])
    func aSyncedGraphHearsNoJump(synced: Bool) {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let graph = Self.graph(declaring: [
            BehaviorVariableSpec(LocomotionGraphNames.isSynced, .bool, synced ? 1 : 0)
        ])
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        Self.settle(&controller, camera: &camera, bridge: bridge)
        bridge.acceptFrame(CameraInput(jump: true, dt: Self.step))
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        #expect(Self.raised(bridge, LocomotionGraphNames.jumpStart) == (synced ? 0 : 1))
    }
}

extension LocomotionBridgeTests {
    /// An idle passes, but a graph that has no transition for its event gives no height.
    @Test(arguments: [false, true])
    func aJumpNeedsTheGraphToTakeItsEvent(takes: Bool) {
        var camera = Self.camera()
        var controller = WalkController(cameraPosition: camera.position)
        let bridge = LocomotionBridge(
            configuration: .synthetic, graph: Self.graph(takesJump: takes)
        )
        Self.settle(&controller, camera: &camera, bridge: bridge)
        bridge.acceptFrame(CameraInput(jump: true, dt: Self.step))
        Self.advance(&controller, camera: &camera, bridge: bridge, steps: 1)
        #expect(Self.raised(bridge, LocomotionGraphNames.jumpStart) == 1)
        #expect(controller.isGrounded != takes)
    }

    /// A press turns the sprint on, holding the key does nothing, and a stop turns it off.
    @Test
    func theSprintKeyIsASwitch() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        func gait(forward: Float = 1, key: Bool) -> LocomotionGait {
            bridge.intent = LocomotionIntent(moveForward: forward, run: true, sprint: key)
            _ = bridge.plan(Self.state())
            return bridge.status.gait
        }
        #expect(gait(key: true) == .sprint)
        #expect(gait(key: false) == .sprint)
        #expect(gait(key: true) == .run)
        #expect(gait(key: false) == .run)
        #expect(gait(key: true) == .sprint)
        #expect(gait(forward: 0, key: true) != .sprint)
        #expect(gait(key: true) == .run, "the stop turned the switch off")
    }

    /// The graph holds the run blend when the player turns back, and no stop is sent.
    @Test
    func aTurnBackHoldsTheBlendWithoutAStop() {
        let hold = ActorGraphNames.cyclicFreeze
        let release = ActorGraphNames.cyclicCrossBlend
        let bridge = LocomotionBridge(
            configuration: .synthetic,
            graph: Self.graph(moreEvents: [hold, release])
        )
        bridge.isThirdPerson = true
        func raised(forward: Float) -> [String] {
            bridge.updateStatus { $0.raisedEvents = [] }
            bridge.intent = LocomotionIntent(moveForward: forward)
            for _ in 0 ..< 40 {
                _ = bridge.plan(Self.state())
            }
            return bridge.status.raisedEvents
        }
        #expect(raised(forward: 1) == [LocomotionGraphNames.moveStart])
        #expect(Set(raised(forward: -1)) == [hold, release], "the status sorts the names")
        #expect(raised(forward: 0) == [LocomotionGraphNames.moveStop])
    }
}
