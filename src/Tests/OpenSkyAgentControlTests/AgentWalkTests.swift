// `input walk`: the steering orders and the router's walk against a fake game.

import Foundation
import OpenSkyAgentControl
import simd
import Testing

struct AgentWalkSteeringTests {
    private func steering(_ points: [SIMD3<Float>], radius: Float = 50) -> AgentWalkSteering {
        AgentWalkSteering(
            route: AgentWalkRoute(waypoints: points, onNavmesh: true), arriveRadius: radius
        )
    }

    @Test func aPointToTheLeftTurnsLeftAndWalks() {
        var walk = steering([[100, 100, 0]])
        let order = walk.order(pose: AgentWalkerPose(feet: .zero, yawDegrees: 0), now: 0)
        // The point lies 45 degrees to the left; a negative turn is a turn left.
        guard case let .steer(turn, forward) = order else {
            Issue.record("no steer: \(order)")
            return
        }
        #expect(abs(turn + 45) < 0.001)
        #expect(forward)
    }

    @Test func aPointBehindTurnsOnTheSpot() {
        var walk = steering([[-100, 0, 0]])
        let order = walk.order(pose: AgentWalkerPose(feet: .zero, yawDegrees: 0), now: 0)
        #expect(order == .steer(turnDegrees: 180, forward: false))
    }

    @Test func aPassedPointGivesWayToTheNext() {
        var walk = steering([[30, 0, 0], [0, 500, 0]])
        let order = walk.order(pose: AgentWalkerPose(feet: .zero, yawDegrees: 90), now: 0)
        #expect(walk.next == 1)
        guard case let .steer(turn, forward) = order else {
            Issue.record("no steer: \(order)")
            return
        }
        #expect(abs(turn) < 0.001)
        #expect(forward)
    }

    @Test func theGoalCountsOnlyWithinTheHeightLimit() {
        var high = steering([[10, 0, 400]])
        #expect(high.order(pose: AgentWalkerPose(feet: .zero, yawDegrees: 0), now: 0) != .arrived)
        var level = steering([[10, 0, 100]])
        #expect(level.order(pose: AgentWalkerPose(feet: .zero, yawDegrees: 0), now: 0) == .arrived)
    }

    @Test func noProgressForThreeSecondsIsStuck() {
        var walk = steering([[1000, 0, 0]])
        let pose = AgentWalkerPose(feet: .zero, yawDegrees: 0)
        #expect(walk.order(pose: pose, now: 0) != .stuck)
        #expect(walk.order(pose: pose, now: 2.9) != .stuck)
        #expect(walk.order(pose: pose, now: 3.1) == .stuck)
    }
}

@MainActor
struct AgentWalkCommandTests {
    private let world = FakeAgentWorld()
    private let router: AgentCommandRouter

    init() {
        let world = world
        router = AgentCommandRouter(world: { world })
    }

    private func walk(_ args: [String: AgentJSON]) -> AgentHandling {
        router.handle(AgentRequest(command: "input.walk", args: args), now: 0)
    }

    @Test func theWalkFollowsTheRouteThenReleasesForward() throws {
        world.walkRoute = AgentWalkRoute(
            waypoints: [[200, 0, 0], [200, 300, 0]], onNavmesh: true
        )
        guard case let .waiting(wait) = walk(["pos": "200,300,0"]) else {
            Issue.record("the walk did not wait")
            return
        }
        var reply: AgentJSON?
        for frame in 0 ..< 200 {
            if let finish = wait.poll(Double(frame) / 60).finish {
                reply = try finish.get()
                break
            }
            world.drawFrame()
        }
        #expect(reply?["arrived"] == true)
        #expect(world.walkTargets == [.point([200, 300, 0])])
        #expect(world.inputLog.first == "hold forward")
        #expect(world.inputLog.last == "release forward")
        let left = simd_distance(world.pose.feet, [200, 300, 0])
        #expect(left <= AgentCommandRouterWalkLimits.radius)
    }

    @Test func aBlockedWalkStepsAsideAndReplansThenFails() {
        world.stride = 0
        world.heldActions.formUnion(["left", "right"])
        world.walkRoute = AgentWalkRoute(waypoints: [[500, 0, 0]], onNavmesh: false)
        guard case let .waiting(wait) = walk(["pos": "500,0,0"]) else {
            Issue.record("the walk did not wait")
            return
        }
        var failure: AgentFailure?
        for frame in 0 ..< 60 * 40 {
            if let finish = wait.poll(Double(frame) / 60).finish {
                if case let .failure(error) = finish { failure = error }
                break
            }
            world.drawFrame()
        }
        #expect(failure?.code == .failed)
        #expect(failure?.message == "input.walk: stuck at 0,0,0")
        // The first route, then one route after each of the four steps aside.
        #expect(world.walkTargets.count == 5)
        #expect(world.inputLog.contains("hold left"))
        #expect(world.inputLog.contains("hold right"))
    }

    @Test func theWalkNeedsOneTargetAndARunningGame() {
        #expect(failure(walk([:])) == .invalidArgument)
        #expect(failure(walk(["ref": "player", "pos": "0,0,0"])) == .invalidArgument)
        world.agentTimeline.paused = true
        #expect(failure(walk(["ref": "0001A2B3"])) == .notReady)
    }

    private func failure(_ handling: AgentHandling) -> AgentErrorCode? {
        if case let .done(.failure(failure)) = handling {
            return failure.code
        }
        return nil
    }
}

private enum AgentCommandRouterWalkLimits {
    /// The default radius plus one stride of the fake walker.
    static let radius: Float = 96 + 10
}
