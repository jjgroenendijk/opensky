// The name a load door shows. See docs/skyrim/world/doors.md#load-doors and
// docs/skyrim/formats/weather.md#regn.

nonisolated public enum LoadDoorName {
    /// Where the door's arrival door stands.
    public enum FarDoor: Equatable, Sendable {
        case missing
        /// The interior cell's own name.
        case interior(name: String?)
        /// The place name at the far door.
        case exterior(place: String)
    }

    /// The title of the door's transition message, or else the far place. It stays empty
    /// rather than show the door's own name.
    public static func resolve(transitionTitle: String?, farDoor: FarDoor) -> String {
        if let transitionTitle, !transitionTitle.isEmpty {
            return transitionTitle
        }
        return switch farDoor {
        case .missing: ""
        case let .interior(name): name ?? ""
        case let .exterior(place): place
        }
    }
}
