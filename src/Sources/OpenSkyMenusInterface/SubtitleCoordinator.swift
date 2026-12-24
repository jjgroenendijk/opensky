import Foundation
public import OpenSkyGameData

nonisolated public enum SubtitleKind: Sendable {
    /// A line in a conversation the player is in.
    case dialogue
    /// A line spoken near the player outside a conversation, such as a scene.
    case general
}

/// How far the speaker of a line stands, and whether its `INFO` forces a subtitle.
nonisolated public struct SubtitlePlacement: Equatable, Sendable {
    /// A line with no known distance, such as one in the player's own conversation.
    public static let near = Self(distance: nil, forced: false)

    public var distance: Float?
    public var forced: Bool

    public init(distance: Float?, forced: Bool) {
        self.distance = distance
        self.forced = forced
    }

    /// A line beyond `maximumDistance` shows no subtitle unless it is forced.
    public func isShown(within maximumDistance: Float) -> Bool {
        forced || (distance ?? 0) <= maximumDistance
    }

    /// Forced lines come first; after that, the nearer speaker.
    public func outranks(_ other: Self) -> Bool {
        if forced != other.forced {
            return forced
        }
        return (distance ?? 0) < (other.distance ?? 0)
    }
}

nonisolated public struct SubtitleSettings: Equatable, Sendable {
    public var dialogue: Bool
    public var general: Bool
    /// `fMaxSubtitleDistance:Interface`, in units.
    public var maximumDistance: Float

    public init(
        dialogue: Bool, general: Bool,
        maximumDistance: Float = PlayerSettingsCatalog.vanillaSubtitleDistance
    ) {
        self.dialogue = dialogue
        self.general = general
        self.maximumDistance = maximumDistance
    }

    public func shows(_ kind: SubtitleKind) -> Bool {
        switch kind {
        case .dialogue: dialogue
        case .general: general
        }
    }
}
