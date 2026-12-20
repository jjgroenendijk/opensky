// Drops a HUD notice whose text showed a moment ago, as the game does. See
// docs/skyrim/scripting/papyrus-script-state.md#player-controls.

import Foundation

nonisolated public struct NoticeRepeatFilter: Equatable, Sendable {
    /// The game remembers this many shown notices.
    public static let memory = 8
    /// A notice whose text showed less than this many seconds ago is dropped.
    public static let window = 5.0

    private var shown: [(text: String, time: Double)] = []

    public init() {}

    /// True when `text` should show at `now`, in seconds. A shown notice is remembered,
    /// unless every remembered one is newer than the window and has another text.
    public mutating func admit(_ text: String, now: Double) -> Bool {
        if let index = shown.firstIndex(where: { $0.text == text }) {
            guard now - shown[index].time >= Self.window else { return false }
            shown[index].time = now
            return true
        }
        if shown.count < Self.memory {
            shown.append((text, now))
        } else if
            let oldest = shown.indices.min(by: { shown[$0].time < shown[$1].time }),
            now - shown[oldest].time >= Self.window
        {
            shown[oldest] = (text, now)
        }
        return true
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.shown.elementsEqual(rhs.shown) { $0.text == $1.text && $0.time == $1.time }
    }
}
