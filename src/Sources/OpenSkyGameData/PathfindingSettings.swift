// The game's `Pathfinding` INI settings that change how walkers avoid each other.
// See docs/skyrim/ai/velocity-obstacles.md.

nonisolated public struct PathfindingSettings: Equatable, Sendable {
    /// `bUseVelocityObstacles`: walkers of a race with flags 2 `0x1` steer by velocity
    /// obstacles. On unless an INI file turns it off.
    public var usesVelocityObstacles = true

    public init() {}

    /// The settings from the game's INI files; a missing value keeps its default.
    public init(ini: INISettings) {
        self.init()
        if
            let raw = ini.string(section: "Pathfinding", key: "bUseVelocityObstacles")?.value,
            let value = Int(raw)
        {
            usesVelocityObstacles = value != 0
        }
    }
}
