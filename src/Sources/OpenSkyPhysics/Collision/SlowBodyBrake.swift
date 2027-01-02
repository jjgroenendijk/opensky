// The brake of the solver on slow bodies, which helps them come to rest.
// See docs/skyrim/physics/rest.md#the-brake-on-slow-bodies.

import Foundation
import OpenSkyFormatsMesh
import simd

/// One row of the game's table, in units and radians a second.
nonisolated private struct SlowBodyLimits {
    let linear: Float
    let angular: Float
    let factor: Float
    let stop: Float

    private init(metres: Float, angular: Float, factor: Float, stop: Float) {
        linear = metres * NIFCollisionModel.havokToEngineScale
        self.angular = angular
        self.factor = factor
        self.stop = stop
    }

    static func row(of level: NIFSolverDeactivation) -> SlowBodyLimits? {
        switch level {
        case .invalid, .off: nil
        case .low: SlowBodyLimits(metres: 0.0981, angular: 0.0962, factor: 0.968, stop: 0.05)
        case .medium: SlowBodyLimits(metres: 0.1668, angular: 0.1636, factor: 0.953, stop: 0.02)
        case .high: SlowBodyLimits(metres: 0.1962, angular: 0.1925, factor: 0.94, stop: 0.0133)
        case .max: SlowBodyLimits(metres: 0.2453, angular: 0.2406, factor: 0.936, stop: 0.01)
        }
    }
}

/// Brakes the slow bodies after one solver iteration.
nonisolated struct SlowBodyBrake {
    /// The game makes 4 iterations in each step of 1/60 s.
    private static let gameIterationsPerSecond: Float = 240

    /// By raw level: its limits, and its factor for one iteration of this solver.
    private let rows: [(limits: SlowBodyLimits, factor: Float)?]

    /// `iterationTime` is the time one iteration stands for. The factor is raised to it, so
    /// another count of iterations brakes as much in a second.
    init(iterationTime: Float) {
        let power = iterationTime * Self.gameIterationsPerSecond
        rows = NIFSolverDeactivation.allCases.map { level in
            SlowBodyLimits.row(of: level).map { ($0, pow($0.factor, power)) }
        }
    }

    /// Only a body in contact, or one of the `jointed` ones, is braked.
    func apply(to bodies: inout [DynamicBody], jointed: Set<Int> = []) {
        for index in bodies.indices
            where !bodies[index].isSleeping
            && (bodies[index].hasContacts || jointed.contains(index))
        {
            brake(&bodies[index])
        }
    }

    private func brake(_ body: inout DynamicBody) {
        guard let (limits, factor) = rows[Int(body.definition.slowBodyLevel.rawValue)] else {
            return
        }
        let spin = body.orientation.inverse.act(body.angularVelocity)
        let share = (simd_abs(body.linearVelocity) / limits.linear
            + simd_abs(spin) / limits.angular).max()
        guard share <= 1 else { return }
        let kept = share <= limits.stop ? 0 : factor
        body.linearVelocity *= kept
        body.angularVelocity *= kept
    }
}
