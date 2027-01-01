// What a package does to its actor when it begins, ends, or changes, and while it
// runs (docs/skyrim/formats/packages.md#events, #pkdt-general-data-12-bytes).

import Foundation
public import OpenSkyFormatsCore

nonisolated extension Package {
    /// `PKDT` interrupt flags (docs/skyrim/formats/packages.md): observe combat, greet corpse.
    public static let watchesFightsFlag: UInt16 = 0x04
    public static let greetsCorpsesFlag: UInt16 = 0x08
    /// A clear bit switches off the aggro radius (docs/skyrim/ai/aggro-radius.md).
    public static let warnsStrangersFlag: UInt16 = 0x40

    public enum EventKind: Equatable, Sendable {
        case begin
        case end
        case change
    }

    /// The idle an event plays and the line its actor says.
    public struct EventAction: Equatable, Sendable {
        public let idle: FormID?
        /// `PDTO` type 0: the actor says a line of this `DIAL`.
        public let topic: FormID?
        /// `PDTO` type 1: the actor says a line of this topic subtype.
        public let topicSubtype: FourCC?

        public var isEmpty: Bool {
            idle == nil && topic == nil && topicSubtype == nil
        }
    }

    /// Nil when the package has no such event or the event does nothing.
    public func action(on kind: EventKind) -> EventAction? {
        let event = switch kind {
        case .begin: details.onBegin
        case .end: details.onEnd
        case .change: details.onChange
        }
        guard let event else { return nil }
        let subtype = event.topic.flatMap { $0.kind == 1 ? FourCC(rawValue: $0.value) : nil }
        let action = EventAction(
            idle: event.idle?.nonNull, topic: event.topic?.topic, topicSubtype: subtype
        )
        return action.isEmpty ? nil : action
    }
}
