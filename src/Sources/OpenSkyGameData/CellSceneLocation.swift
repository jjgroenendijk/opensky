public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// Stable identity of one built cell. Exterior cells drive grid streaming;
/// interior cells are addressed by CELL FormID because they have no XCLC.
///
/// `Hashable` because runtime state that outlives a cell — `WorldStateStore`'s
/// per-cell dirty counts — keys dictionaries by the cell a mutation happened
/// in, long after that cell was evicted.
nonisolated public enum CellSceneLocation: Hashable, Sendable {
    case exterior(CellCoordinate)
    case interior(FormID)
}

nonisolated extension CellSceneLocation {
    /// A total order over cell identities, so a dictionary of resident cells
    /// can be visited reproducibly. Exteriors sort by grid coordinate and come
    /// before every interior, which sorts by CELL FormID.
    public static func isOrderedBefore(_ lhs: CellSceneLocation, _ rhs: CellSceneLocation) -> Bool {
        switch (lhs, rhs) {
        case let (.exterior(left), .exterior(right)):
            (left.x, left.y) < (right.x, right.y)
        case let (.interior(left), .interior(right)):
            left.rawValue < right.rawValue
        case (.exterior, .interior):
            true
        case (.interior, .exterior):
            false
        }
    }
}

/// The interior cell or the worldspace a reference stands in. A distance between two
/// references only means something inside one of them.
nonisolated public enum SceneSpace: Equatable, Sendable {
    case interior(FormID)
    /// The worldspace's editor ID, in lower case.
    case worldspace(String)

    /// Nil when the place, or the worldspace of an exterior, is not known.
    public init?(location: CellSceneLocation?, worldspace: String?) {
        switch location {
        case let .interior(cell)?: self = .interior(cell)
        case .exterior?:
            guard let worldspace else { return nil }
            self = .worldspace(worldspace.lowercased())
        case nil: return nil
        }
    }

    /// Whether the two are one place. An unknown one counts as the same.
    public static func match(_ lhs: SceneSpace?, _ rhs: SceneSpace?) -> Bool {
        guard let lhs, let rhs else { return true }
        return lhs == rhs
    }
}
