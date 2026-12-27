// When a body counts as still: two checks compare its pose with a stored one, whatever its
// speed. See docs/skyrim/physics/rest.md.

import OpenSkyFormatsMesh
import simd

/// The two running checks of one body.
nonisolated struct BodyRest: Equatable {
    private var fast = RestCheck()
    private var slow = RestCheck()

    /// Whether either check passed often enough in a row.
    var isStill: Bool {
        max(fast.passes, slow.passes) >= RestCheckRule.passesNeeded
    }

    /// Runs the checks that are due after `seconds` more.
    mutating func advance(_ body: DynamicBody, by seconds: Float) {
        fast.advance(body, by: seconds, rule: .fast)
        slow.advance(body, by: seconds, rule: .slow)
    }
}

/// How often a check runs, and how far the body may be from the stored pose.
nonisolated struct RestCheckRule {
    static let passesNeeded = 6
    static let fast = Self(interval: 4.0 / 60, metres: 0.02, turn: 0.04)
    static let slow = Self(interval: 16.0 / 60, metres: 0.08, turn: 0.16)

    let interval: Float
    /// Units the centre of mass may move.
    let distance: Float
    /// The distance between the two unit quaternions.
    let turn: Float

    private init(interval: Float, metres: Float, turn: Float) {
        self.interval = interval
        distance = metres * NIFCollisionModel.havokToEngineScale
        self.turn = turn
    }
}

nonisolated private struct RestCheck: Equatable {
    private(set) var passes = 0
    private var elapsed: Float = 0
    private var pose: BodyPose?

    /// A pass keeps the stored pose, so a slow creep adds up and fails in the end.
    mutating func advance(_ body: DynamicBody, by seconds: Float, rule: RestCheckRule) {
        elapsed += seconds
        guard elapsed + 0.0001 >= rule.interval else { return }
        elapsed = max(0, elapsed - rule.interval)
        if let pose, pose.isNear(body, rule: rule) {
            passes += 1
        } else {
            passes = 0
            pose = BodyPose(body)
        }
    }
}

/// A body's pose at one moment.
nonisolated private struct BodyPose: Equatable {
    private let position: SIMD3<Float>
    private let orientation: SIMD4<Float>

    init(_ body: DynamicBody) {
        position = body.position
        orientation = body.orientation.vector
    }

    func isNear(_ body: DynamicBody, rule: RestCheckRule) -> Bool {
        let other = body.orientation.vector
        // A quaternion and its negative are one rotation.
        let turn = min(simd_distance(orientation, other), simd_distance(orientation, -other))
        return simd_distance(position, body.position) <= rule.distance && turn <= rule.turn
    }
}
