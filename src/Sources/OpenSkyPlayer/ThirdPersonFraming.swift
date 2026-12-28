// Where the third-person eye sits beside its orbit point: one offset with the weapon away and
// one with it drawn. See docs/skyrim/camera/player-camera.md#the-third-person-pivot.

import Foundation

nonisolated public struct ThirdPersonFraming: Equatable, Sendable {
    /// Right, forward, and up from the orbit point, turned with the view.
    public static let weaponAway = SIMD3<Float>(30, 0, -10)
    public static let weaponDrawn = SIMD3<Float>(0, -100, 20)
    /// On a horse and on a flying mount alike.
    public static let riderWeaponDrawn = SIMD3<Float>(0, -150, 90)
    public static let flyingMount = SIMD3<Float>(0, -600, 0)
    /// Times the frame time, this is the share of the way left that one frame glides.
    public static let glideRate: Float = 3

    static let drawEvents = ["BeginWeaponDraw", "weaponDraw"]
    static let sheatheEvent = "weaponSheathe"

    /// The offset on foot the camera shows and the one it glides to. A new game has 0 in both
    /// until the first change.
    public private(set) var offset: SIMD3<Float>
    public private(set) var target: SIMD3<Float>
    /// The offset shown on the mount; nil on foot.
    public private(set) var riderOffset: SIMD3<Float>?
    private var wasBeast: Bool?
    private var rightHandType: Int32 = 0

    /// A load gives the save's target, which the camera shows at once.
    public init(target: SIMD3<Float> = .zero) {
        offset = target
        self.target = target
    }

    static func isFramingEvent(_ name: String) -> Bool {
        (drawEvents + [sheatheEvent]).contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Acts on one event of the player's graph.
    public mutating func hear(_ name: String) {
        guard Self.isFramingEvent(name) else { return }
        target = name.caseInsensitiveCompare(Self.sheatheEvent) == .orderedSame
            ? Self.weaponAway : Self.weaponDrawn
    }

    /// The start and the end of a beast form put the weapon away.
    public mutating func note(isBeast: Bool) {
        if let wasBeast, wasBeast != isBeast {
            target = Self.weaponAway
        }
        wasBeast = isBeast
    }

    /// Notes the right hand's `iRightHandType`. A rider whose weapon gives way to an empty hand, a
    /// staff, a spell, or a torch has it put away, before the graph plays the sheathe.
    public mutating func note(rightHandType: Int32, isRiding: Bool) {
        if
            isRiding, MountRules.isMountedWeapon(self.rightHandType),
            !MountRules.isMountedWeapon(rightHandType)
        {
            target = Self.weaponAway
        }
        self.rightHandType = rightHandType
    }

    /// A ride starts at the mount's offset at once, with a drawn weapon too.
    public mutating func beginRide(offset: SIMD3<Float>?) {
        riderOffset = offset
    }

    /// One frame's glide. `mount` is the mount's own offset, nil on foot.
    public mutating func advance(mount: SIMD3<Float>?, dt: Float) {
        offset = Self.glided(offset, to: target, dt: dt)
        riderOffset = mount.map { mount in
            let goal = target == Self.weaponDrawn ? Self.riderWeaponDrawn : mount
            return Self.glided(riderOffset ?? goal, to: goal, dt: dt)
        }
    }

    /// Entering third person starts at the target.
    public mutating func snap() {
        offset = target
        riderOffset = nil
    }

    private static func glided(
        _ value: SIMD3<Float>, to goal: SIMD3<Float>, dt: Float
    ) -> SIMD3<Float> {
        let share = max(glideRate * dt, 0)
        return share >= 1 ? goal : value + (goal - value) * share
    }
}
