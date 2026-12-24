// Session-stable identity for object references. `FormID` is file-relative and
// `ResolvedFormID` keeps the MAST spelling, so neither is a safe key. Rules:
// docs/skyrim/formats/formid.md and docs/opensky/core/reference-identity.md.

import Foundation

/// Session-stable identity of an object reference: a plugin reference (plugin
/// plus 24-bit object ID) or a generated one (a sequence number). Every plugin
/// key sorts first, by lowercased plugin name then object ID.
nonisolated public enum ReferenceKey: Hashable, Sendable {
    /// Defining plugin plus low 24 bits of the FormID. The associated `name`
    /// is always lowercased — plugin file names are case-insensitive on the
    /// game's original platform and MAST spelling varies between plugins, so
    /// every construction path normalizes it. Build these through
    /// `init(resolved:)` or `resolve(_:using:)` rather than by hand.
    case plugin(name: String, objectID: UInt32)

    /// Runtime-created reference, sequence-numbered by
    /// `GeneratedReferenceAllocator`.
    case generated(UInt64)

    /// The player. `.generated(0)` is reserved by the allocator, so it never
    /// collides and needs no plugin. It is an identity only: nothing draws it.
    /// See docs/opensky/core/reference-identity.md.
    public static let player = ReferenceKey.generated(0)

    /// `PlayerRef`, the player's placed reference in `Skyrim.esm` (UESP "Skyrim Mod:FormIDs").
    public static let playerReference = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x14)

    /// `.player` for `PlayerRef`, else this key. A record that names the player
    /// by its reference means the one player identity the engine uses.
    public var namingPlayer: ReferenceKey {
        self == Self.playerReference ? .player : self
    }

    /// Normalizes the resolved plugin name to lowercase.
    public init(resolved: ResolvedFormID) {
        self = .plugin(name: resolved.plugin.lowercased(), objectID: resolved.objectID)
    }

    /// Resolves a file-relative FormID against its owning plugin's master
    /// list. Nil for the null FormID, which means "no reference".
    public static func resolve(_ id: FormID, using resolver: FormIDResolver) -> ReferenceKey? {
        guard let resolved = resolver.resolve(id) else { return nil }
        return ReferenceKey(resolved: resolved)
    }
}

nonisolated extension ReferenceKey {
    /// The name's length stands in for the name. Hashing the whole plugin name on every
    /// dictionary read was a measured cost; two plugins rarely share an object ID.
    public func hash(into hasher: inout Hasher) {
        switch self {
        case let .plugin(name, objectID):
            hasher.combine(UInt64(objectID) | UInt64(name.utf8.count) << 32)
        case let .generated(sequence):
            hasher.combine(sequence)
        }
    }

    /// The object ID nearly always decides, so it is compared before the name.
    public static func == (lhs: ReferenceKey, rhs: ReferenceKey) -> Bool {
        switch (lhs, rhs) {
        case let (.plugin(leftName, leftObject), .plugin(rightName, rightObject)):
            leftObject == rightObject && leftName == rightName
        case let (.generated(left), .generated(right)):
            left == right
        default:
            false
        }
    }
}

nonisolated extension ReferenceKey: Comparable {
    public static func < (lhs: ReferenceKey, rhs: ReferenceKey) -> Bool {
        switch (lhs, rhs) {
        case let (.plugin(leftName, leftObject), .plugin(rightName, rightObject)):
            leftName == rightName ? leftObject < rightObject : leftName < rightName
        case let (.generated(left), .generated(right)):
            left < right
        case (.plugin, .generated):
            true
        case (.generated, .plugin):
            false
        }
    }
}

nonisolated extension ReferenceKey: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .plugin(name, objectID):
            // `%06X` by hand: `String(format:)` cost a millisecond a frame in leveled rolls.
            name + ":" + String(repeating: "0", count: max(0, 6 - Self.hexDigits(objectID)))
                + String(objectID, radix: 16, uppercase: true)
        case let .generated(sequence):
            "generated:\(sequence)"
        }
    }

    private static func hexDigits(_ value: UInt32) -> Int {
        max(1, (UInt32.bitWidth - value.leadingZeroBitCount + 3) / 4)
    }
}

/// Hands out `ReferenceKey.generated` values in order. No clock and no
/// randomness, so the same events give the same keys; saving identity means
/// saving `nextSequence`.
nonisolated public struct GeneratedReferenceAllocator: Hashable, Sendable {
    /// Sequence number the next `allocate()` will hand out. Starts at 1; 0 is
    /// reserved and never allocated, so it stays usable as a sentinel.
    public private(set) var nextSequence: UInt64

    /// Pass a previously saved `nextSequence` to resume allocating where a
    /// restored session left off.
    public init(nextSequence: UInt64 = 1) {
        self.nextSequence = nextSequence
    }

    public mutating func allocate() -> ReferenceKey {
        let sequence = nextSequence
        nextSequence += 1
        return .generated(sequence)
    }
}
