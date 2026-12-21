// The two graph events that switch an actor's front/back tilt
// (docs/skyrim/actors/actor-tilt.md#when-the-tilt-is-reset).

import Foundation

nonisolated public enum CharacterPitchEvents {
    public static let disable = "DisableCharacterPitch"
    public static let enable = "EnableCharacterPitch"

    /// True or false for the two events, any case; nil for every other event.
    public static func pitchEnabled(by event: String) -> Bool? {
        if event.caseInsensitiveCompare(enable) == .orderedSame {
            return true
        }
        if event.caseInsensitiveCompare(disable) == .orderedSame {
            return false
        }
        return nil
    }
}
