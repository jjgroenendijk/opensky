public import OpenSkyMenusInterface

/// What the world adapters use of `SaveGameWorldAdapter`.
public protocol SaveGameWorldPort: AnyObject {
    /// The game cannot save now.
    var isSavingDisabled: Bool { get }
    /// The pause menu's Load row cannot be chosen now.
    var isLoadingDisabled: Bool { get }
    func autosave(_ trigger: AutosaveTrigger)
    func quickload()
    func requestSave(autosave: Bool) -> Bool
    func resetPlayTime()
    var saveRows: [SaveSlotRow] { get }
}
