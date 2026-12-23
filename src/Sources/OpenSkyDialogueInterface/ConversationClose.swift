// How a conversation with the player ends (docs/skyrim/dialogue/mode.md#when-the-menu-closes).

public import OpenSkyFormatsESM

/// What closes the dialogue menu.
nonisolated public enum ConversationClose: Equatable, Sendable {
    /// A response with the goodbye flag was said to its end.
    case goodbye
    /// The back key, a list with nothing left, or a time without a choice.
    case leaving
    /// The session takes the menu away, as when another menu replaces it.
    case dismissed
}

/// The last words of a speaker whose conversation closed, already recorded as said.
nonisolated public struct DialogueFarewell: Equatable, Sendable {
    public let info: FormID
    /// A walk-away line cuts the line that still plays; a parting line waits for its end.
    public let cutsVoice: Bool

    public init(info: FormID, cutsVoice: Bool) {
        self.info = info
        self.cutsVoice = cutsVoice
    }
}
