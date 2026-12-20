// `input.walk`: walks the player to a reference or a point with turn and forward
// input, along the navmesh route the game plans.

import Foundation

extension AgentCommandRouter {
    static let walkDefaultRadius: Float = 96
    static let walkDefaultSeconds: Float = 120

    func walk(
        _ args: AgentArguments,
        world: any AgentControlWorld,
        now: Double
    ) throws(AgentFailure) -> AgentHandling {
        let target = try walkTarget(args)
        let radius = try args.optionalFloat("radius") ?? Self.walkDefaultRadius
        guard radius > 0, radius <= 4096 else { throw args.invalid("radius", "in (0, 4096]") }
        let seconds = try args.optionalFloat("seconds") ?? Self.walkDefaultSeconds
        guard seconds > 0, seconds <= 600 else { throw args.invalid("seconds", "in (0, 600]") }
        guard !world.agentTimeline.paused else {
            throw AgentFailure(.notReady, "input.walk: the game is paused; resume it first")
        }
        let job = try AgentWalkJob(
            world: world, target: target, radius: radius, started: now, seconds: Double(seconds)
        )
        return .waiting(AgentWait { clock in job.poll(clock) })
    }

    private func walkTarget(_ args: AgentArguments) throws(AgentFailure) -> AgentWalkTarget {
        let reference = try args.optionalString("ref")
        guard (reference == nil) != !args.has("pos") else {
            throw AgentFailure(.invalidArgument, "input.walk: give ref or pos, not both")
        }
        if let reference {
            return .reference(reference)
        }
        return try .point(args.vector("pos"))
    }
}
