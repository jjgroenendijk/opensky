// Whether the path of an NPC's shot to its aim point is free.
// See docs/skyrim/combat/archery.md#the-line-of-fire.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyPhysics
import simd

/// One question of an attack that waits to fire: is the way to the target free?
nonisolated public struct CombatFireLine: Equatable, Sendable {
    public enum Weapon: Equatable, Sendable {
        case bow(MeleeWeaponProfile)
        case spell(ReferenceKey)
    }

    public let shooter: CombatActorObservation
    public let target: MeleeTarget
    public let targetVelocity: SIMD3<Float>
    public let weapon: Weapon
    /// The targets of the shooter's combat group. One of them in the way does not block.
    public var foes: Set<ReferenceKey> = []
    /// Asks for the shot from this far beside where the shooter stands.
    public var shift = SIMD3<Float>.zero
    /// The line has been blocked for too long, so a large blast aims at the normal point.
    public var aimsNormally = false

    public init(
        shooter: CombatActorObservation, target: MeleeTarget,
        targetVelocity: SIMD3<Float>, weapon: Weapon
    ) {
        self.shooter = shooter
        self.target = target
        self.targetVelocity = targetVelocity
        self.weapon = weapon
    }
}

/// How long the line of fire has been blocked without a break.
nonisolated struct BlockedFireLine: Equatable, Sendable {
    /// Blocked for longer than this, the shot counts as blocked, in seconds.
    static let limit: Float = 1.5

    private var seconds: Float?

    var isBlocked: Bool {
        (seconds ?? 0) > Self.limit
    }

    mutating func pass(_ time: Float) {
        seconds = seconds.map { $0 + time }
    }

    mutating func note(isClear: Bool) {
        seconds = isClear ? nil : seconds ?? 0
    }
}

/// The two tests before a held shot leaves: the aim first, then the line of fire.
nonisolated struct FiringCheck: Equatable, Sendable {
    /// The state the newest test of the line ran with, which the shot then keeps.
    private(set) var aimsNormally = false
    private var line = BlockedFireLine()
    private var untilCheck: Float = 0

    /// True when the shot may leave now. `isClear` gets whether a large blast aims at the
    /// normal point. The yaws are radians; the first step checks at once.
    mutating func step(
        yaw: Float, directionToTarget: Float, deltaTime: Float, isClear: (Bool) -> Bool
    ) -> Bool {
        line.pass(deltaTime)
        untilCheck -= deltaTime
        guard untilCheck <= 0 else { return false }
        untilCheck += RangedFiringHold.checkInterval
        guard RangedFiringHold.isInArc(yaw: yaw, directionToTarget: directionToTarget)
        else { return false }
        aimsNormally = line.isBlocked
        let clear = isClear(aimsNormally)
        line.note(isClear: clear)
        return clear
    }
}

/// The path of one shot, as the test before the release follows it.
nonisolated struct FirePath: Equatable, Sendable {
    /// An arc is cut into this many pieces of equal flat length.
    static let arcPieces = 4
    /// A thinner shot is tested as a ball of this radius, the ray of the game.
    static let thinnest: Float = 1

    let from: SIMD3<Float>
    let to: SIMD3<Float>
    let speed: Float
    /// Units per second squared, downwards. Zero flies straight.
    let gravity: Float
    let radius: Float
    /// Zero without an explosion.
    let blastRadius: Float

    /// The corners of the path, the start point included.
    var points: [SIMD3<Float>] {
        let offset = to - from
        let flat = SIMD3(offset.x, offset.y, 0)
        let distance = simd_length(flat)
        guard gravity > 0, speed > 0, distance > Float.ulpOfOne else { return [from, to] }
        let launch = NPCArcheryAim.ballistic(from: from, to: to, speed: speed, gravity: gravity)
        let cosine = simd_length(SIMD2(launch.x, launch.y))
        guard cosine > Float.ulpOfOne else { return [from, to] }
        return (0 ... Self.arcPieces).map { piece in
            let share = Float(piece) / Float(Self.arcPieces)
            let time = distance * share / (speed * cosine)
            let rise = launch.z * speed * time - 0.5 * gravity * time * time
            return from + flat * share + SIMD3(0, 0, rise)
        }
    }

    /// Whether the first thing in the way lets the shot pass.
    func isClear(
        to target: MeleeTarget, actors: [MeleeTarget], foes: Set<ReferenceKey>,
        sweep: (ShapeSweepQuery) -> ShapeSweepHit?
    ) -> Bool {
        let corners = points
        for (start, end) in zip(corners, corners.dropFirst()) {
            guard let hit = obstacle(from: start, to: end, actors: actors, sweep: sweep)
            else { continue }
            if let actor = hit.impact.target {
                return actor == target.key || foes.contains(actor)
            }
            return reachesPastWall(hit, target: target, sweep: sweep)
        }
        return true
    }

    /// A blast at the wall still reaches the target: it is near the aim point, and a ray from
    /// just before the wall to the middle of the target is free.
    private func reachesPastWall(
        _ hit: (impact: ProjectileImpact, before: SIMD3<Float>), target: MeleeTarget,
        sweep: (ShapeSweepQuery) -> ShapeSweepHit?
    ) -> Bool {
        guard
            blastRadius > 0, simd_distance(hit.impact.position, to) < blastRadius
        else { return false }
        return FirePath(
            from: hit.before, to: target.centre, speed: 0, gravity: 0, radius: 0, blastRadius: 0
        ).obstacle(from: hit.before, to: target.centre, actors: [], sweep: sweep) == nil
    }

    /// The first thing on one straight piece. The sweep samples its way at a fixed number of
    /// places, so a long piece is cut until those places lie closer than the ball is wide.
    private func obstacle(
        from start: SIMD3<Float>, to end: SIMD3<Float>, actors: [MeleeTarget],
        sweep: (ShapeSweepQuery) -> ShapeSweepHit?
    ) -> (impact: ProjectileImpact, before: SIMD3<Float>)? {
        let ball = max(radius.isFinite ? radius : 0, Self.thinnest)
        let length = simd_distance(start, end)
        guard length.isFinite, length > Float.ulpOfOne else { return nil }
        let direction = (end - start) / length
        let stride = 2 * ball * Float(ShapeSweeper.sampleCount)
        let count = Int((length / stride).rounded(.up))
        for index in 0 ..< count {
            let from = start + direction * (stride * Float(index))
            let to = index == count - 1 ? end : from + direction * stride
            guard
                let impact = ProjectileImpactQuery.first(
                    step: ProjectileStep(from: from, to: to, radius: ball),
                    targets: actors, shooter: nil, sweep: sweep
                )
            else { continue }
            return (impact, from + direction * max(0, impact.distance - Self.thinnest))
        }
        return nil
    }
}
