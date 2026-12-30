// One scripted move of a reference over time, as `TranslateTo` and the spline moves start
// it. Pure. The path, its speed, and its turning are the game's
// (docs/skyrim/scripting/papyrus-translation.md).

import Foundation
import OpenSkyFormatsCore
public import OpenSkyScriptingInterface
public import OpenSkyWorldState
import simd

nonisolated public struct PapyrusTranslation: Equatable, Sendable {
    /// What one update reached. Both can come in the same update.
    public struct Events: OptionSet, Sendable {
        public let rawValue: UInt8

        public static let almostComplete = Self(rawValue: 1)
        /// Both the position and the rotation arrived.
        public static let complete = Self(rawValue: 2)

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }
    }

    /// The progress `OnTranslationAlmostComplete` waits for.
    static let almostCompleteProgress: Float = 0.9
    /// The least distance of one update, which also moves an object with no speed.
    static let leastStep: Float = 0.05
    /// A body that moves and turns less than this in an update has no velocity.
    private static let stillDistance: Float = 0.07
    private static let stillAngle: Float = 0.002

    /// The move as a save keeps it.
    public private(set) var saved: SavedTranslation
    /// Units per second in the last update.
    public private(set) var velocity = SIMD3<Float>.zero
    /// Radians per second in the last update, around the world's axes.
    public private(set) var angularVelocity = SIMD3<Float>.zero

    /// Nil for a value that is not finite.
    public init?(_ saved: SavedTranslation) {
        let vectors = [saved.start, saved.target].flatMap { [$0.position, $0.tangent, $0.rotation] }
            + [saved.rotation, SIMD3(saved.speed, saved.maxRotationSpeed, saved.progress)]
        guard vectors.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { return nil }
        self.saved = saved
        self.saved.maxRotationSpeed = max(0, saved.maxRotationSpeed)
        self.saved.progress = min(max(saved.progress, 0), 1)
    }

    public var position: SIMD3<Float> {
        saved.progress < 1 ? position(at: saved.progress) : saved.target.position
    }

    /// Euler angles in radians, as `ReferenceTransformOverride` stores them.
    public var rotation: SIMD3<Float> {
        saved.rotation
    }

    public func pose(scale: Float) -> ReferenceTransformOverride {
        ReferenceTransformOverride(position: position, rotation: rotation, scale: scale)
    }

    /// Another call turned the object. The next update turns it back, within the cap.
    mutating func turn(to rotation: SIMD3<Float>) {
        saved.rotation = rotation
    }

    public mutating func advance(by seconds: Float) -> Events {
        guard seconds.isFinite, seconds > 0 else { return [] }
        let before = pose(scale: 1)
        var events: Events = []
        if saved.progress < 1 {
            let next = nextProgress(step: max(saved.speed * seconds, Self.leastStep))
            if
                saved.progress < Self.almostCompleteProgress, next >= Self.almostCompleteProgress
            {
                events.insert(.almostComplete)
            }
            saved.progress = next
        }
        if turn(seconds: seconds), saved.progress >= 1 {
            events.insert(.complete)
        }
        measureVelocity(from: before, seconds: seconds)
        return events
    }

    // MARK: - The path

    private func position(at progress: Float) -> SIMD3<Float> {
        let (start, target) = (saved.start, saved.target)
        let (square, cube) = (progress * progress, progress * progress * progress)
        var point = start.position * (2 * cube - 3 * square + 1)
        point += start.tangent * (cube - 2 * square + progress)
        point += target.position * (3 * square - 2 * cube)
        point += target.tangent * (cube - square)
        if let height = height(of: point - start.position) {
            point.z = start.position.z + height
        }
        return point
    }

    /// The way the curve goes at `progress`, not normalised.
    private func direction(at progress: Float) -> SIMD3<Float> {
        let (start, target) = (saved.start, saved.target)
        let square = progress * progress
        var way = (target.position - start.position) * (6 * progress - 6 * square)
        way += start.tangent * (3 * square - 4 * progress + 1)
        way += target.tangent * (3 * square - 2 * progress)
        if let height = height(of: way) {
            way.z = height
        }
        return way
    }

    /// The climb of a flat `offset`: the height goes with the share of the straight line. Nil
    /// for a nearly vertical move, whose height follows the curve.
    private func height(of offset: SIMD3<Float>) -> Float? {
        let line = saved.target.position - saved.start.position
        let flat = line.x * line.x + line.y * line.y
        guard flat > 0.001 else { return nil }
        return line.z * (offset.x * line.x + offset.y * line.y) / flat
    }

    /// The progress whose point is about one `step` from the present one, or 1 at the end.
    private func nextProgress(step: Float) -> Float {
        let target = saved.target.position
        let length = simd_distance(saved.start.position, target)
        guard length > 0 else { return 1 }
        let here = position(at: saved.progress)
        let endFactor: Float = simd_distance(here, target) > step ? 0.1 : 0.01
        let endWidth = min(max(0.1 * step / length * endFactor, 0.0001), 0.1)
        var (low, high) = (saved.progress, Float(1))
        var guess = min(saved.progress + 1.5 * step / length, 1)
        while true {
            let distance = simd_distance(position(at: guess), here)
            if distance < 0.9 * step {
                guard guess < 1 - endWidth else { return 1 }
                low = guess
            } else if distance > 1.1 * step {
                high = guess
            } else {
                return guess
            }
            let middle = (low + high) / 2
            guard middle > low, middle < high else { return middle }
            guess = middle
        }
    }

    // MARK: - The turn

    /// Turns towards the wanted rotation. True when the rest fitted in the cap.
    private mutating func turn(seconds: Float) -> Bool {
        let wanted = wantedRotation
        let left = Self.shortTurn(from: saved.rotation, to: wanted)
        let cap = saved.maxRotationSpeed > 0 ? saved.maxRotationSpeed * seconds : Float.infinity
        guard simd_reduce_max(simd_abs(left)) > cap else {
            saved.rotation = wanted
            return true
        }
        saved.rotation += simd_clamp(left, SIMD3(repeating: -cap), SIMD3(repeating: cap))
        return false
    }

    private var wantedRotation: SIMD3<Float> {
        let progress = saved.progress
        guard progress < 1 else { return saved.target.rotation }
        switch saved.turning {
        case .alongMove:
            let turn = Self.shortTurn(from: saved.start.rotation, to: saved.target.rotation)
            return saved.start.rotation + turn * (progress * progress * (3 - 2 * progress))
        case .facesPath:
            let way = direction(at: progress)
            return way == .zero ? saved.rotation : Self.facing(along: way)
        }
    }

    /// The angles that point the object's +Y axis along `way` and keep its side level. A
    /// vertical way has no level side.
    static func facing(along way: SIMD3<Float>) -> SIMD3<Float> {
        let flat = simd_length(SIMD2(way.x, way.y))
        guard flat > 0 else { return .zero }
        let unit = way / simd_length(way)
        let (level, east, north) = (flat / simd_length(way), way.x / flat, way.y / flat)
        return SIMD3(
            -atan2f(unit.z * north, level), asinf(min(max(unit.z * east, -1), 1)),
            atan2f(level * east, north)
        )
    }

    /// Each axis turns its own short way.
    static func shortTurn(from: SIMD3<Float>, to: SIMD3<Float>) -> SIMD3<Float> {
        let raw = to - from
        return SIMD3(wrapped(raw.x), wrapped(raw.y), wrapped(raw.z))
    }

    /// `angle` in `-pi ... pi`.
    private static func wrapped(_ angle: Float) -> Float {
        guard abs(angle) > .pi else { return angle }
        let turn = 2 * Float.pi
        let folded = (angle + .pi).truncatingRemainder(dividingBy: turn)
        return (folded < 0 ? folded + turn : folded) - .pi
    }

    private mutating func measureVelocity(
        from before: ReferenceTransformOverride, seconds: Float
    ) {
        let travel = position - before.position
        let turn = Self.orientation(rotation) * Self.orientation(before.rotation).inverse
        let shortest = turn.real < 0 ? -turn : turn
        let angle = shortest.angle
        guard simd_length(travel) > Self.stillDistance || angle > Self.stillAngle else {
            velocity = .zero
            angularVelocity = .zero
            return
        }
        velocity = travel / seconds
        angularVelocity = angle > 0 ? shortest.axis * angle / seconds : .zero
    }

    private static func orientation(_ rotation: SIMD3<Float>) -> simd_quatf {
        MatrixMath.orientation(
            of: MatrixMath.placement(position: .zero, rotation: rotation, scale: 1)
        )
    }

    /// The object's drawn +Y axis, after all three angles.
    static func forward(of rotation: SIMD3<Float>) -> SIMD3<Float> {
        orientation(rotation).act(SIMD3(0, 1, 0))
    }
}
