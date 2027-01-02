// The hit frame of an attack clip. Its payload names the hand that strikes, so the event
// keeps it on the way to combat. See docs/skyrim/combat/hit-frames.md#blows.

import Foundation

nonisolated public struct HitFrameEvent: Equatable, Sendable {
    public static let name = "HitFrame"
    private static let left = "Left"
    /// The events that reach the game with their payload: the hand of a blow, the dragon's
    /// node that holds or drops a grabbed body (docs/skyrim/world/dragon-grab.md), and the
    /// editor ID of an animation object.
    private static let withPayload: Set = [
        name, "FlightActionGrab", "FlightActionRelease", AnimationObjectEvent.load,
        AnimationObjectEvent.draw
    ]

    public let namesLeft: Bool

    /// Nil when `text` is not a hit frame: `HitFrame`, or it with a payload after a dot.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts[0] == Self.name else { return nil }
        namesLeft = parts.count > 1 && parts[1].caseInsensitiveCompare(Self.left) == .orderedSame
    }

    /// The names of one update's events, with the payload of those the game reads it from.
    /// An annotation reports `HitFrame.Left` twice, as the event and as its whole text; it
    /// is one hit frame.
    public static func heardNames(_ events: [BehaviorEvent], unbound: [String]) -> [String] {
        let names = events.compactMap { event in
            event.name.map(withPayload.contains) == true ? event.text : event.name
        }
        guard names.contains(where: { Self($0) != nil }) else { return names + unbound }
        return names + unbound.filter { Self($0) == nil || !names.contains($0) }
    }

    /// What a script or a waiting idle hears: the plain name, then the whole text.
    public static func scriptNames(of heard: String) -> [String] {
        let plain = heard.split(separator: ".", maxSplits: 1).first.map(String.init) ?? heard
        return withPayload.contains(plain) && plain != heard ? [plain, heard] : [heard]
    }
}
