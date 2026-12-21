// The door a random door linked itself to. Both doors carry it, so both lead to
// each other from then on. See docs/skyrim/world/random-doors.md.

import Foundation
public import OpenSkyFormatsESM

nonisolated public struct ReferenceDoorLink: WorldStateComponent, Hashable, Sendable {
    public let door: ReferenceKey
    /// Which of its base's destinations this door used last; nil for the door it found.
    public let destinationIndex: Int?

    public static var componentKind: WorldStateComponentKind {
        .doorLink
    }

    public init(door: ReferenceKey, destinationIndex: Int? = nil) {
        self.door = door
        self.destinationIndex = destinationIndex
    }
}

nonisolated extension WorldStateComponentKind {
    /// A link changes no geometry; the door build reads it when the door is used.
    public static let doorLink = Self(rawValue: "doorLink", order: 48, affectsCellBuild: false)
}
