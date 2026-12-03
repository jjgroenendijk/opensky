public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

/// What the world adapters use of `MessageWorldAdapter`.
public protocol MessageWorldPort: AnyObject {
    func buildMessage(_ key: ReferenceKey, arguments: [Float]) -> BuiltMessage?
    var messageEditorIDs: [String] { get }
    func messageKey(editorID: String) -> ReferenceKey?
    /// The name a quest alias gave `reference`, built over `baseName`, or nil without one.
    func questDisplayName(of reference: ReferenceKey, baseName: String) -> String?
}
