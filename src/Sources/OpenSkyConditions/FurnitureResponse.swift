// What the furniture lines of the response files ask for, and how each changes an
// actor's sit state. See docs/skyrim/world/furniture.md#sitting-down-and-standing-up.

import Foundation

/// One furniture action of the response files.
nonisolated public enum FurnitureResponse: Equatable, Sendable {
    case enterChair
    case enterBed
    case exitChair
    case exitBed
    /// The player's exit, for a chair or a bed: it frees the furniture in any sit state.
    case exitPlayer

    /// The action names the vanilla response files use, lowercased.
    static let actions: [String: Self] = [
        "chairenterhandler": .enterChair,
        "playerchairenterhandler": .enterChair,
        "bedenterhandler": .enterBed,
        "playerbedenterhandler": .enterBed,
        "chairfurnitureexithandler": .exitChair,
        "bedfurnitureexithandler": .exitBed,
        "playerfurnitureexithandler": .exitPlayer
    ]

    public init?(action: String) {
        guard let response = Self.actions[action.lowercased()] else { return nil }
        self = response
    }

    public var isExit: Bool {
        switch self {
        case .enterChair, .enterBed: false
        case .exitChair, .exitBed, .exitPlayer: true
        }
    }

    /// The sit state after the response, or nil when it does nothing. An NPC's exit
    /// acts only in sit states 1 to 4; the player's exit has no such check. An enter
    /// makes an actor that is on its way into the furniture seated.
    public func sitState(after state: FurnitureUse.SitState) -> FurnitureUse.SitState? {
        switch self {
        case .exitPlayer: .notSitting
        case .exitChair, .exitBed: state == .notSitting ? nil : .notSitting
        case .enterChair, .enterBed:
            state == .loading || state == .readyToSit ? .sitting : nil
        }
    }
}
