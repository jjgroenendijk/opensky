// The points on an actor's body that sight and light use.
// See docs/skyrim/ai/body-points.md.

import simd

/// A point the line-of-sight sweep can hit.
nonisolated public enum ActorBodyPoint: String, CaseIterable, Sendable {
    case middle, upper, lower
}

/// Where the four points of one actor are now, in world space.
nonisolated public struct ActorBodyPoints: Equatable, Sendable {
    public let eye: SIMD3<Float>
    public let upper: SIMD3<Float>
    public let middle: SIMD3<Float>
    public let lower: SIMD3<Float>

    /// The shares of the full height above the feet, for a point without its bone.
    static let upperShare: Float = 0.85
    static let middleShare: Float = 0.5
    static let lowerShare: Float = 0.15
    /// What a sneaking actor keeps of each height. The bones already crouch.
    static let sneakShare: Float = 0.57

    /// What the points are worked out from.
    public struct Body: Equatable, Sendable {
        public var feet: SIMD3<Float>
        /// The eye height above the feet, scaled.
        public var eyeHeight: Float
        /// The height of the actor's box times its full scale.
        public var fullHeight: Float
        /// Sneaks, and neither swims nor rides.
        public var isSneaking = false
        public var headBone: SIMD3<Float>?
        public var torsoBone: SIMD3<Float>?

        public init(feet: SIMD3<Float>, eyeHeight: Float, fullHeight: Float) {
            self.feet = feet
            self.eyeHeight = eyeHeight
            self.fullHeight = fullHeight
        }
    }

    public init(_ body: Body) {
        let share = body.isSneaking ? Self.sneakShare : 1
        func above(_ height: Float) -> SIMD3<Float> {
            body.feet + SIMD3(0, 0, height * share)
        }
        eye = body.headBone ?? above(body.eyeHeight)
        upper = body.headBone ?? above(body.fullHeight * Self.upperShare)
        middle = body.torsoBone ?? above(body.fullHeight * Self.middleShare)
        lower = above(body.fullHeight * Self.lowerShare)
    }

    public subscript(point: ActorBodyPoint) -> SIMD3<Float> {
        switch point {
        case .middle: middle
        case .upper: upper
        case .lower: lower
        }
    }

    /// The points a line-of-sight sweep tries, in order: all three for the player as
    /// either side and for the observer's combat target, else the upper one alone.
    public static func sweep(isFull: Bool) -> [ActorBodyPoint] {
        isFull ? [.middle, .upper, .lower] : [.upper]
    }
}

/// The skeleton nodes of the body points, from a race's `BPTD` record: the `BPNT` node of
/// the head part and of the torso part.
nonisolated public struct BodyPointNodes: Equatable, Sendable {
    /// `BPND` part types.
    static let torsoPart: UInt8 = 0
    static let headPart: UInt8 = 1

    public private(set) var head: String?
    public private(set) var torso: String?

    /// No node is known, as without records.
    public init() {}

    public init(parts: [(type: UInt8?, node: String?)]) {
        func node(_ type: UInt8) -> String? {
            parts.first { $0.type == type }?.node.flatMap { $0.isEmpty ? nil : $0 }
        }
        head = node(Self.headPart)
        torso = node(Self.torsoPart)
    }
}

/// The eye height of an actor other than the player without a head bone, before its scale.
nonisolated public enum ActorEyeHeight: Sendable {
    private static let firstPersonNode: Float = 120.5
    private static let withoutFirstPerson: Float = 118

    /// The first-person camera node, or its stand-in until that skeleton is loaded.
    public static func actor(isFirstPersonLoaded: Bool) -> Float {
        isFirstPersonLoaded ? firstPersonNode : withoutFirstPerson
    }
}
