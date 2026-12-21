// The door a random door linked itself to. Both doors carry it, so both lead to
// each other from then on. See docs/skyrim/world/random-doors.md.

import Foundation
public import OpenSkyFormatsESM

nonisolated public struct ReferenceDoorLink: WorldStateComponent, Hashable, Sendable {
    public let door: ReferenceKey

    public static var componentKind: WorldStateComponentKind {
        .doorLink
    }

    public init(door: ReferenceKey) {
        self.door = door
    }
}

/// Which destination the last search through a base `DOOR` record tried. Kept under the
/// base's key, so every door of that base shares it.
nonisolated public struct RandomDoorMemory: WorldStateComponent, Hashable, Sendable {
    public let lastIndex: Int

    public static var componentKind: WorldStateComponentKind {
        .randomDoorMemory
    }

    public init(lastIndex: Int) {
        self.lastIndex = lastIndex
    }
}

nonisolated extension WorldStateComponentKind {
    /// A link changes no geometry; the door build reads it when the door is used.
    public static let doorLink = Self(rawValue: "doorLink", order: 48, affectsCellBuild: false)
    public static let randomDoorMemory = Self(
        rawValue: "randomDoorMemory", order: 57, affectsCellBuild: false
    )
}
