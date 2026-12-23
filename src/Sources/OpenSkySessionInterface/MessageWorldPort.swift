public import OpenSkyFormatsESM
public import OpenSkyMenusInterface
public import OpenSkyQuestsInterface

/// What the world adapters use of `MessageWorldAdapter`.
public protocol MessageWorldPort: AnyObject {
    func buildMessage(_ key: ReferenceKey, arguments: [Float]) -> BuiltMessage?
    var messageEditorIDs: [String] { get }
    func messageKey(editorID: String) -> ReferenceKey?
    /// The name a quest alias gave `reference`, built over `baseName`, or nil without one.
    func questDisplayName(of reference: ReferenceKey, baseName: String) -> String?
    /// The text of `name`, built over `baseName`, or nil when its `MESG` is gone.
    func text(of name: QuestDisplayName, baseName: String) -> String?
    /// The `FULL` of the `MESG` a record of `quest` names, with its tags still in it.
    func displayMessage(_ message: FormID, of quest: FormID) -> String?
}
