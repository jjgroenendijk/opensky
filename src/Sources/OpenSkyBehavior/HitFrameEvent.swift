// The hit frame of an attack clip. Its payload names the hand that strikes, so the event
// keeps it on the way to combat. See docs/skyrim/combat/hit-frames.md#blows.

import Foundation

nonisolated public struct HitFrameEvent: Equatable, Sendable {
    public static let name = "HitFrame"
    private static let left = "Left"

    public let namesLeft: Bool

    /// Nil when `text` is not a hit frame: `HitFrame`, or it with a payload after a dot.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts[0] == Self.name else { return nil }
        namesLeft = parts.count > 1 && parts[1].caseInsensitiveCompare(Self.left) == .orderedSame
    }

    /// The names of one update's events, a hit frame with its payload. An annotation reports
    /// `HitFrame.Left` twice, as the event and as its whole text; it is one hit frame.
    public static func heardNames(_ events: [BehaviorEvent], unbound: [String]) -> [String] {
        let names = events.compactMap { $0.name == name ? $0.text : $0.name }
        guard names.contains(where: { Self($0) != nil }) else { return names + unbound }
        return names + unbound.filter { Self($0) == nil || !names.contains($0) }
    }

    /// What a script or a waiting idle hears: the plain name, then the whole text.
    public static func scriptNames(of heard: String) -> [String] {
        Self(heard) == nil || heard == name ? [heard] : [name, heard]
    }
}
