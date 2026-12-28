// The graph-event drain for the footstep director: clip-trigger events are
// handed over once, the queue is bounded, and reset or pause leaves nothing to
// replay. See docs/skyrim/world/walk-mode.md.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyPlayer
import simd
import Testing

struct LocomotionBridgeEventDrainTests {
    @Test func firedClipTriggersReachTheDrainExactlyOnce() throws {
        let bridge = LocomotionBridge(configuration: .synthetic)
        try bridge.attach(graph: Self.triggeringGraph())

        // The trigger sits at 0.4 s into the clip, so one step is not enough.
        var fired: [String] = []
        for _ in 0 ..< 60 {
            _ = bridge.plan(Self.state())
            fired += bridge.graphEvents.drain(bridge.footstepEventConsumer)
        }

        #expect(fired.contains(Self.triggerEvent))
        // The second drain of the same steps returns nothing: draining consumes.
        #expect(bridge.graphEvents.drain(bridge.footstepEventConsumer).isEmpty)
    }

    /// Combat and magic hear the vanilla name, footsteps and scripts the graph's own.
    @Test func aRenamedEventIsDrainedUnderBothNames() {
        let queue = LocomotionGraphEventQueue()
        let engine = queue.addConsumer()
        let scripts = queue.addConsumer()
        queue.changes = ["myswing": "weaponSwing", "hitframe": nil]
        queue.enqueue([], unbound: ["mySwing", "HitFrame", "FootLeft"])
        #expect(queue.drain(engine) == ["weaponSwing", "FootLeft"])
        #expect(queue.drainRaw(scripts) == ["mySwing", "HitFrame", "FootLeft"])
        #expect(queue.drain(engine).isEmpty)
    }

    /// Combat hears which hand strikes; a script hears the plain name and the whole text.
    @Test func aHitFrameKeepsItsHandForCombat() {
        let queue = LocomotionGraphEventQueue()
        let engine = queue.addConsumer()
        let scripts = queue.addConsumer()
        let fired = BehaviorEvent(id: 1, name: "HitFrame", payload: "Left")
        queue.enqueue([fired], unbound: ["HitFrame.Left", "FootLeft"])
        #expect(queue.drain(engine) == ["HitFrame.Left", "FootLeft"])
        #expect(queue.drainRaw(scripts) == ["HitFrame", "HitFrame.Left", "FootLeft"])

        queue.changes = ["hitframe": nil]
        queue.enqueue([fired])
        #expect(queue.drain(engine).isEmpty)
    }

    @Test func drainedEventsMatchTheStatusReadoutWithoutRepeating() throws {
        let bridge = LocomotionBridge(configuration: .synthetic)
        try bridge.attach(graph: Self.triggeringGraph())
        for _ in 0 ..< 60 {
            _ = bridge.plan(Self.state())
        }

        let drained = bridge.graphEvents.drain(bridge.footstepEventConsumer)
        #expect(!drained.isEmpty)
        // The bounded readout still holds its copy — it is not consumed.
        #expect(bridge.status.recentGraphEvents.contains(Self.triggerEvent))
        #expect(bridge.graphEvents.drain(bridge.footstepEventConsumer).isEmpty)
    }

    @Test func undrainedEventsStayBoundedAndKeepTheNewest() throws {
        let bridge = LocomotionBridge(configuration: .synthetic)
        try bridge.attach(graph: Self.triggeringGraph())
        for _ in 0 ..< 2000 {
            _ = bridge.plan(Self.state())
        }

        let drained = bridge.graphEvents.drain(bridge.footstepEventConsumer)
        #expect(drained.count <= LocomotionGraphEventQueue.limit)
        #expect(!drained.isEmpty)
    }

    @Test func resetDropsQueuedEvents() throws {
        let bridge = LocomotionBridge(configuration: .synthetic)
        try bridge.attach(graph: Self.triggeringGraph())
        for _ in 0 ..< 60 {
            _ = bridge.plan(Self.state())
        }

        bridge.reset()

        #expect(bridge.graphEvents.drain(bridge.footstepEventConsumer).isEmpty)
    }

    @Test func restartingTheGraphsKeepsThemRunningAndDropsQueuedEvents() throws {
        let bridge = LocomotionBridge(configuration: .synthetic)
        let graph = try Self.triggeringGraph()
        bridge.attach(graph: graph)
        for _ in 0 ..< 60 {
            _ = bridge.plan(Self.state())
        }

        bridge.restartGraphs()

        #expect(graph.isActive)
        #expect(bridge.graphEvents.drain(bridge.footstepEventConsumer).isEmpty)
    }

    @Test func pausedFrameQueuesNothing() throws {
        let bridge = LocomotionBridge(configuration: .synthetic)
        try bridge.attach(graph: Self.triggeringGraph())

        for _ in 0 ..< 60 {
            _ = bridge.plan(Self.state(dt: 0))
        }

        #expect(bridge.graphEvents.drain(bridge.footstepEventConsumer).isEmpty)
    }

    @Test func detachedGraphQueuesNothing() {
        let bridge = LocomotionBridge(configuration: .synthetic)

        for _ in 0 ..< 10 {
            _ = bridge.plan(Self.state())
        }

        #expect(bridge.graphEvents.drain(bridge.footstepEventConsumer).isEmpty)
    }

    // MARK: - Fixture

    private static let triggerEvent = "FootLeft"

    private static func state(
        dt: Float = WalkController.fixedTimeStep
    ) -> LocomotionStepState {
        LocomotionStepState(
            feetPosition: SIMD3<Float>(),
            verticalVelocity: 0,
            isGrounded: true,
            yaw: 0,
            dt: dt
        )
    }

    /// A looping clip whose trigger array raises one footstep event per cycle,
    /// which is the shape of every vanilla locomotion clip.
    private static func triggeringGraph() throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip()
        var table = BehaviorObjectTable()
        let triggers = table.add(
            BehaviorFixture.clipTriggers(
                [BehaviorTriggerSpec(localTime: 0.4, eventId: 0)]
            ),
            at: 0x100
        )
        let root = table.add(
            BehaviorFixture.clipGenerator(
                "walk", animationName: "walk", triggers: triggers
            ),
            at: 0x200
        )
        return BehaviorFixture.instance(
            root: root,
            table: table,
            data: BehaviorFixture.graphData(variables: [], events: [triggerEvent]),
            clips: BehaviorClipTable(byName: ["walk": clip])
        )
    }
}
