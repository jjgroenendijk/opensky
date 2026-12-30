// What the rider asks of a ridden dragon: lock or switch a target, attack it, and land.
// The rider does not steer; the dragon circles and breathes through its graph (UESP
// "Skyrim:Dragon Riding"). Pure; the mount coordinator is the shell.
// See docs/skyrim/world/dragon-riding.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// What the ridden dragon's breath asks of its graph this step.
nonisolated enum RiddenDragonBreathStep: Equatable, Sendable {
    /// Raise `shoutStart`: the inhale clip.
    case inhale
    /// Raise `shoutRelease`: the exhale clip, whose `Voice_SpellFire_Event` casts.
    case exhale
    /// Cast the breath at the locked target now.
    case fire
}

/// What a ridden dragon flies now. A change of it plans a new path.
nonisolated enum RiddenDragonCourse: Equatable, Sendable {
    case patrol
    case flight
    case circle
    case attack
    case landing
}

/// The rider's orders and the ridden flight numbers. The attack radius, the breath range, the
/// breath aim, and the breath interval are OpenSky's: no setting names them.
nonisolated public struct RiddenDragonOrders: Equatable, Sendable {
    /// The circle round the orbit marker, drawn again for each lap, and its height above it.
    static let circleRadii: ClosedRange<Float> = 3000 ... 8000
    static let circleHeight: Float = 2000
    /// The circle round the orbit marker during a flight.
    static let flightRadius: Float = 100
    /// The patrol marker is reached this close to it, flat.
    static let patrolRadius: Float = 100
    static let attackRadius: Float = 1500
    /// The farthest a ridden dragon breathes at its target from.
    static let breathRange: Float = 3500
    /// How far off the dragon's heading, in radians, the target may be for a breath: in
    /// front of the wings. A circling dragon has its target about 73 degrees to the side.
    static let breathAim: Float = .pi / 2
    static let breathInterval: Float = 6
    /// The length of `shout_flightinhale.hkx`.
    static let inhaleSeconds: Float = 1
    /// Ours: the breath casts after this long in the exhale when no graph fires the event.
    static let exhaleFallbackSeconds: Float = 1

    public typealias BreathPhase = DragonBreathPhase

    /// The land order was carried out: the dragon comes down.
    public var isLanding = false
    /// Started by calling a landing off; while it runs, land and cancel orders are ignored.
    public var landTimer: Float = 0
    static let landTimerSeconds: Float = 3
    public var lockedTarget: ReferenceKey?
    public var isAttacking = false
    /// The target the last Switch Target order picked.
    public var switchedTarget: ReferenceKey?
    /// The dragon circles here without an order.
    public var orbitMarker: SIMD3<Float>?
    /// This lap's radius round the orbit marker.
    var circleRadius = RiddenDragonOrders.circleRadii.lowerBound
    public var breathCooldown: Float = 0
    public var breath = BreathPhase.ready
    /// The sneak toggle at the last step: a change is the attack key.
    var lastSneak: Bool?
    /// The actors gathered when the lock was taken, in order. A dropped target passes
    /// the lock to the next one.
    public var lockCandidates: [ReferenceKey] = []
    /// The travel point and the order that waits for it.
    public var travel = RiddenDragonTravel(at: .zero)
    /// The course of the last step.
    var lastCourse: RiddenDragonCourse?

    public init() {}

    /// The rider asked for a landing, and it waits or the dragon comes down.
    public var landingRequested: Bool {
        isLanding || travel.waiting == .land
    }

    var course: RiddenDragonCourse {
        if isLanding {
            return .landing
        }
        if isAttacking {
            return .attack
        }
        guard travel.waiting == nil else { return .patrol }
        return travel.isFlightMarked ? .flight : .circle
    }

    /// The travel point sits on the player, and the dragon keeps to the speed cap.
    func isPinned(_ reads: RiddenTravelReads) -> Bool {
        travel.isHeldOnPlayer(reads) || (travel.waiting == nil && isLanding && !isAttacking)
    }

    /// Ends the attack; the lock stays.
    mutating func stopAttack() {
        isAttacking = false
        breath = .ready
    }

    /// Ends the lock and the attack on its target.
    mutating func unlock() {
        lockedTarget = nil
        lockCandidates = []
        isAttacking = false
        breath = .ready
    }

    /// One press of the lock button: unlocks, or locks the first candidate.
    /// - Returns: false when there was no lock and no candidate.
    mutating func pressLock(_ candidates: () -> [ReferenceKey]) -> Bool {
        guard lockedTarget == nil else {
            unlock()
            return true
        }
        let gathered = candidates()
        guard let first = gathered.first else { return false }
        lockCandidates = gathered
        lockedTarget = first
        return true
    }

    /// The Jump button of one step. As a toggle, each press flips the lock. Otherwise a
    /// press locks and the lock ends when the button comes up.
    /// - Returns: false when a press found no candidate.
    mutating func takeLockButton(
        _ button: (pressed: Bool, held: Bool), isToggle: Bool,
        candidates: () -> [ReferenceKey]
    ) -> Bool {
        guard !isToggle else {
            return button.pressed ? pressLock(candidates) : true
        }
        if !button.held {
            unlock()
        } else if button.pressed, lockedTarget == nil {
            return pressLock(candidates)
        }
        return true
    }

    /// The locked target dropped: the lock moves to the next stored candidate that
    /// `isValid` accepts, wrapping round the list, or ends with none. The attack ends.
    mutating func passLock(isValid: (ReferenceKey) -> Bool) {
        guard let dropped = lockedTarget else { return }
        let count = lockCandidates.count
        let start = lockCandidates.firstIndex(of: dropped) ?? -1
        let list = lockCandidates
        let next = (0 ..< count)
            .map { list[(start + 1 + $0) % count] }
            .first { $0 != dropped && isValid($0) }
        guard let next else {
            unlock()
            return
        }
        lockCandidates.removeAll { $0 == dropped }
        lockedTarget = next
        isAttacking = false
        breath = .ready
    }

    /// Switch Target (keys 1 and 2): locks the next actor in view, left to right, or the
    /// one before it. Switching calls the attack off (UESP "Skyrim:Dragon Riding").
    /// - Returns: false when nothing is in view.
    public mutating func switchTarget(among candidates: [ReferenceKey], forward: Bool) -> Bool {
        guard !candidates.isEmpty else { return false }
        let step = forward ? 1 : -1
        let next = if let current = lockedTarget.flatMap(candidates.firstIndex(of:)) {
            (current + step + candidates.count) % candidates.count
        } else {
            forward ? 0 : candidates.count - 1
        }
        lockedTarget = candidates[next]
        switchedTarget = candidates[next]
        isAttacking = false
        breath = .ready
        return true
    }

    /// The dragon starts its own fight: it locks an enemy and attacks it.
    mutating func startFight(with enemy: ReferenceKey) {
        lockedTarget = enemy
        isAttacking = true
        breath = .ready
    }

    /// Attack (the sneak key): needs a locked target. Returns false without one.
    mutating func toggleAttack() -> Bool {
        guard lockedTarget != nil else { return false }
        isAttacking.toggle()
        return true
    }

    /// The flight goal. `target` is nil once the target is dead or gone.
    func goal(orbitMarker fallback: SIMD3<Float>, target: SIMD3<Float>?) -> DragonFlightGoal {
        let centre = (orbitMarker ?? fallback) + SIMD3(0, 0, Self.circleHeight)
        switch course {
        case .landing: return .ground(nil)
        case .patrol: return .marker(travel.patrolMarker, radius: Self.patrolRadius)
        case .flight: return .circle(center: centre, radius: Self.flightRadius)
        case .circle: return .circle(center: centre, radius: circleRadius)
        case .attack:
            guard let target else { return .circle(center: centre, radius: circleRadius) }
            return .circle(center: target, radius: Self.attackRadius)
        }
    }

    /// The breath's next graph step. It starts once the cooldown is over and the target
    /// is in range ahead; it casts on the exhale's `Voice_SpellFire_Event` (`fired`).
    mutating func advanceBreath(
        from mouth: (feet: SIMD3<Float>, yaw: Float), at target: SIMD3<Float>?, fired: Bool,
        deltaTime: Float
    ) -> RiddenDragonBreathStep? {
        let (feet, yaw) = mouth
        let delta = max(deltaTime, 0)
        breathCooldown = max(0, breathCooldown - delta)
        switch breath {
        case .ready:
            guard isAttacking, let target, breathCooldown <= 0, Self.inReach(feet, yaw, target)
            else { return nil }
            breath = .inhaling(seconds: 0)
            return .inhale
        case let .inhaling(seconds):
            let elapsed = seconds + delta
            guard elapsed >= Self.inhaleSeconds else {
                breath = .inhaling(seconds: elapsed)
                return nil
            }
            breath = .exhaling(seconds: 0)
            return .exhale
        case let .exhaling(seconds):
            let elapsed = seconds + delta
            guard fired || elapsed >= Self.exhaleFallbackSeconds else {
                breath = .exhaling(seconds: elapsed)
                return nil
            }
            breath = .ready
            breathCooldown = Self.breathInterval
            return target == nil ? nil : .fire
        }
    }

    /// In range, and ahead of the dragon within the breath aim.
    static func inReach(_ feet: SIMD3<Float>, _ yaw: Float, _ target: SIMD3<Float>) -> Bool {
        guard simd_distance(feet, target) <= breathRange else { return false }
        let offset = SIMD2(target.x - feet.x, target.y - feet.y)
        guard simd_length(offset) > 1 else { return true }
        return abs(remainder(atan2(offset.y, offset.x) - yaw, 2 * Float.pi)) <= breathAim
    }
}
