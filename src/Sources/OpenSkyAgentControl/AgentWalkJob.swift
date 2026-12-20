// One running `input.walk`: it turns and holds forward each poll, and steps aside when
// something stands in the way (docs/opensky/tools/game-commands.md#walking).

import Foundation
import OpenSkyFormatsCore
import simd

@MainActor
final class AgentWalkJob {
    /// A blocked walk steps aside this many times, left and right in turn, before it fails.
    static let sidesteps = 4
    /// How long one step aside holds its strafe key.
    static let sidestepSeconds = 0.6

    private weak var world: (any AgentControlWorld)?
    private let target: AgentWalkTarget
    private let started: Double
    private let seconds: Double
    private let start: AgentWalkerPose
    private var steering: AgentWalkSteering
    private var held: Set<String> = []
    private var sidestepsTaken = 0
    private var sidestepEnds: Double?

    init(
        world: any AgentControlWorld,
        target: AgentWalkTarget,
        radius: Float,
        started: Double,
        seconds: Double
    ) throws(AgentFailure) {
        self.world = world
        self.target = target
        self.started = started
        self.seconds = seconds
        start = try world.walker.walkerPose()
        steering = try AgentWalkSteering(
            route: world.walker.walkRoute(to: target, from: start.feet), arriveRadius: radius
        )
    }

    func poll(_ clock: Double) -> AgentWaitStep {
        guard let world else {
            return .done(.failure(AgentFailure(.notReady, "the game closed")))
        }
        do throws(AgentFailure) {
            let pose = try world.walker.walkerPose()
            guard clock - started <= seconds else {
                return finish(.failure(AgentFailure(
                    .timeout, "input.walk: not there within \(Int(seconds)) s"
                )))
            }
            if let ends = sidestepEnds {
                guard clock >= ends else { return .wait }
                sidestepEnds = nil
                try hold([])
                try steering.replan(world.walker.walkRoute(to: target, from: pose.feet))
            }
            switch steering.order(pose: pose, now: clock) {
            case .arrived:
                return finish(.success(reply(pose)))
            case .stuck:
                guard sidestepsTaken < Self.sidesteps else {
                    return finish(.failure(AgentFailure(
                        .failed, "input.walk: stuck at \(Self.text(pose.feet))"
                    )))
                }
                try hold(["forward", sidestepsTaken.isMultiple(of: 2) ? "left" : "right"])
                sidestepsTaken += 1
                sidestepEnds = clock + Self.sidestepSeconds
            case let .steer(turn, forward):
                if turn != 0 {
                    try world.look(yawDegrees: turn, pitchDegrees: 0)
                }
                try hold(forward ? ["forward"] : [])
            }
            return .wait
        } catch {
            return finish(.failure(error))
        }
    }

    /// Holds exactly these actions, releasing the others this walk holds.
    private func hold(_ actions: Set<String>) throws(AgentFailure) {
        guard let world else { return }
        for action in held.subtracting(actions).sorted() {
            _ = try world.applyInput(action, phase: .release)
        }
        for action in actions.subtracting(held).sorted() {
            _ = try world.applyInput(action, phase: .hold)
        }
        held = actions
    }

    private func finish(_ result: Result<AgentJSON, AgentFailure>) -> AgentWaitStep {
        attempt { try hold([]) }
        return .done(result)
    }

    private func reply(_ pose: AgentWalkerPose) -> AgentJSON {
        [
            "arrived": true,
            "feet": .init(pose.feet),
            "walked": .init(simd_distance(pose.feet, start.feet)),
            "onNavmesh": .bool(steering.route.onNavmesh),
            "waypoints": .init(steering.route.waypoints.count),
            "sidesteps": .init(sidestepsTaken)
        ]
    }

    private static func text(_ point: SIMD3<Float>) -> String {
        "\(Int(point.x)),\(Int(point.y)),\(Int(point.z))"
    }
}
