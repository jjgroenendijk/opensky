// How near the player must be for an automatic door to open or show its name, from the
// `fAutoDoor*` settings, and the fade before a door's load
// (docs/skyrim/world/doors.md#automatic-doors).

public import OpenSkyGameData

nonisolated public struct DoorSettings: Equatable, Sendable {
    /// `fAutoDoorActivateDistance`: the feet must be this near the door reference too.
    public var autoActivateDistance: Float = 350
    /// `fAutoDoorDisplayDistance`: an automatic door this near names itself on the HUD.
    public var autoDisplayDistance: Float = 700
    /// The fade to black when the player uses a door with the use key, or walks into one.
    public var normalFade = DoorFade.normalDoor
    public var automaticFade = DoorFade.automaticDoor

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fAutoDoorActivateDistance", into: &settings, \.autoActivateDistance)
        store.read("fAutoDoorDisplayDistance", into: &settings, \.autoDisplayDistance)
        return settings
    }
}

/// How the view darkens before a door's load: it holds for `wait` seconds, then turns
/// black over `seconds` (docs/skyrim/ui/loading-screens.md#timeline).
nonisolated public struct DoorFade: Equatable, Sendable {
    public var wait: Double
    public var seconds: Double

    /// A teleport that is not the player using a door: the view goes dark at once.
    public static let none = Self(wait: 0, seconds: 0)
    public static let normalDoor = Self(wait: 0.01, seconds: 0.4)
    public static let automaticDoor = Self(wait: 0, seconds: 0.5)

    public var total: Double {
        wait + seconds
    }
}
