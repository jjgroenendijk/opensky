// The search of an actor that flees outside combat: what a step costs and where it may stop.
// See docs/skyrim/combat/fleeing.md#the-run-without-a-door.

import simd

nonisolated public struct NavigationFlight: Equatable, Sendable {
    public static let dangerRadius: Float = 256
    static let backwardCost: Float = 1_000_000
    static let doorDistanceFactor: Float = 10

    /// Where each foe stood at the start of the run.
    public let threats: [SIMD3<Float>]
    /// Where the run starts.
    public let origin: SIMD3<Float>
    /// How far from `origin` the run ends at least, measured flat.
    public let clearance: Float
    /// The run has a door as its goal, so any place may be its end.
    public let headsForDoor: Bool
    /// The radius of the danger circle round each foe.
    public let radius: Float
    private let middle: SIMD2<Float>

    public init(
        threats: [SIMD3<Float>], origin: SIMD3<Float>, clearance: Float, headsForDoor: Bool,
        radius: Float = dangerRadius
    ) {
        self.threats = threats
        self.origin = origin
        self.clearance = clearance
        self.headsForDoor = headsForDoor
        self.radius = radius
        let sum = threats.reduce(SIMD2<Float>.zero) { $0 + Self.flat($1) }
        middle = sum / Float(max(threats.count, 1))
    }

    private static func flat(_ point: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2(point.x, point.y)
    }

    private func danger(at point: SIMD3<Float>) -> Float {
        let radius = radius * radius
        return threats.reduce(0) { sum, threat in
            let distance = simd_distance_squared(Self.flat(point), Self.flat(threat))
            return distance < radius ? sum + radius * (1 - distance / radius) : sum
        }
    }

    public func stepCost(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float {
        let step = Self.flat(end) - Self.flat(start)
        let toFoes = middle - Self.flat(start)
        let length = simd_length(step)
        let scale = length * simd_length(toFoes)
        let cosine = scale > 0 && !threats.isEmpty ? simd_dot(step, toFoes) / scale : 0
        return length + danger(at: end) + Self.backwardCost * max(cosine, 0)
    }

    /// What is left to a door at `goal`; 0 without one.
    public func remainingCost(from point: SIMD3<Float>, to goal: SIMD3<Float>) -> Float {
        headsForDoor
            ? Self.doorDistanceFactor * simd_distance(Self.flat(point), Self.flat(goal)) : 0
    }

    /// Whether a run without a door may end on a triangle with its centre at `point`.
    public func mayStop(at point: SIMD3<Float>) -> Bool {
        !headsForDoor
            && simd_distance(Self.flat(point), Self.flat(origin)) >= clearance
            && threats.allSatisfy {
                simd_distance(Self.flat(point), Self.flat($0)) >= radius
            }
    }
}
