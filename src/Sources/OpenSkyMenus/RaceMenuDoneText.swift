// The race menu's Done questions, from string settings. See docs/skyrim/ui/race-menu.md.

public import OpenSkyGameData

nonisolated public enum RaceMenuDoneText: String, GameSettingTextKey {
    /// The full menu's question before the name field.
    case confirm = "sRSMConfirm"
    /// The limited menu's question; Dawnguard.esm sets it.
    case finished = "sRSMFinishedWarning"
    case ok = "sOk"
    case cancel = "sCancel"

    public var fallback: String {
        switch self {
        case .confirm: "Are you sure you want to be this character?"
        case .finished: "Finished?"
        case .ok: "Ok"
        case .cancel: "Cancel"
        }
    }
}
