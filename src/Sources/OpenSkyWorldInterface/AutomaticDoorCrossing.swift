// When an automatic door reacts to the player: the distance crossing one of the two
// `fAutoDoor*` thresholds, and the gates every crossing passes
// (docs/skyrim/world/doors.md#automatic-doors).

/// What one frame's change of distance to an automatic door means.
nonisolated public struct AutomaticDoorCrossing: Equatable, Sendable {
    /// The distance came in past `fAutoDoorDisplayDistance`: show the To line.
    public var entersDisplay = false
    /// The distance came in past `fAutoDoorActivateDistance`: use the door.
    public var entersActivate = false
    /// The distance went out past either threshold: clear the To line.
    public var leaves = false

    public init(entersDisplay: Bool = false, entersActivate: Bool = false, leaves: Bool = false) {
        self.entersDisplay = entersDisplay
        self.entersActivate = entersActivate
        self.leaves = leaves
    }

    /// The crossings from `previous` to `current`. With no previous distance, the first
    /// frame after the door loads, nothing crosses.
    public static func between(
        _ previous: Float?, _ current: Float, settings: DoorSettings
    ) -> Self {
        guard let previous else { return Self() }
        let display = settings.autoDisplayDistance
        let activate = settings.autoActivateDistance
        let comesIn = { (threshold: Float) in previous > threshold && current <= threshold }
        let goesOut = { (threshold: Float) in previous <= threshold && current > threshold }
        return Self(
            entersDisplay: comesIn(display),
            entersActivate: comesIn(activate),
            leaves: goesOut(display) || goesOut(activate)
        )
    }

    /// Whether automatic doors may react: Activate free, or fighting locked as well. A
    /// locked fighting group is the one exemption from the Activate lock.
    public static func allowsPlayer(activateLocked: Bool, fightingLocked: Bool) -> Bool {
        !activateLocked || fightingLocked
    }
}
