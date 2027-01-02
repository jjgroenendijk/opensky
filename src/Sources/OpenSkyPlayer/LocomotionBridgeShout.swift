import OpenSkyBehavior

nonisolated extension LocomotionBridge {
    /// Whether the player's graph is in a shout.
    public var isShouting: Bool {
        graph?.variable(named: "IsShouting")?.boolValue == true
    }
}
