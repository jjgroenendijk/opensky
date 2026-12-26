// A clip annotation that loads or shows an animation object (`ANIO`), such as
// `AnimObjDraw.AnimObjectSkeletonKey`. The object's own `BNAM` event takes it off.
// See docs/skyrim/animation/animation-events.md.

import Foundation

nonisolated public enum AnimationObjectEvent: Equatable, Sendable {
    /// Loads the `ANIO` with this editor ID and attaches it hidden.
    case load(editorID: String)
    /// Shows the `ANIO` with this editor ID, when an earlier event loaded it.
    case draw(editorID: String)

    /// The annotation names this parser reads, folded the way `HKXGapCensus` folds them.
    public static let handledEvents = [load + ".*", draw + ".*"]

    static let load = "AnimObjLoad"
    static let draw = "AnimObjDraw"

    /// Nil for any other annotation, or an empty editor ID.
    public static func parse(_ text: String) -> AnimationObjectEvent? {
        guard let dot = text.firstIndex(of: ".") else { return nil }
        let editorID = String(text[text.index(after: dot)...])
        guard !editorID.isEmpty else { return nil }
        let event = text[..<dot]
        if event.caseInsensitiveCompare(load) == .orderedSame {
            return .load(editorID: editorID)
        }
        if event.caseInsensitiveCompare(draw) == .orderedSame {
            return .draw(editorID: editorID)
        }
        return nil
    }

    /// The event as a clip writes it.
    public var text: String {
        switch self {
        case let .load(editorID): Self.load + "." + editorID
        case let .draw(editorID): Self.draw + "." + editorID
        }
    }
}
