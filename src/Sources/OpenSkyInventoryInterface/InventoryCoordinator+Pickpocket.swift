import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated public enum PocketMove: Equatable, Sendable {
    case take, place
}

/// A menu row while a pocket is open: `copy` is the one it stands for, nil for the plain item.
nonisolated public struct PocketRow: Equatable, Sendable {
    public let item: FormID
    public let count: Int32
    public let copy: ItemCopy?
    public let move: PocketMove

    public init(item: FormID, count: Int32, copy: ItemCopy?, move: PocketMove) {
        self.item = item
        self.count = count
        self.copy = copy
        self.move = move
    }
}

/// What one pickpocket take did.
nonisolated public enum PickpocketOutcome: Equatable, Sendable {
    case took(item: String, chance: Int)
    case placed(item: String, chance: Int)
    /// The Poisoned perk: a placed poison lands on the target instead.
    case poisoned(item: String, chance: Int)
    /// The roll failed: the target noticed and the crime was reported.
    case caught(item: String, chance: Int, bounty: Int32)
    /// An equipped item needs a Can Pickpocket Equipped Item perk.
    case equipped(String)
    case failed(String)
    case unavailable

    public var wasCaught: Bool {
        if case .caught = self {
            return true
        }
        return false
    }
}
