public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

/// What the world adapters use of `DialogueMenuController`.
public protocol DialogueMenuPort: AnyObject {
    associatedtype DialogueMenuModel: DialogueMenuModelPort
    func begin(with speaker: ReferenceKey)
    /// Opens the conversation with `topic`, or with the speaker's normal greeting when it is
    /// nil or has no response that passes.
    func forceGreet(from speaker: ReferenceKey, topic: Package.GreetingTopic?)
    func close()
    var isOpen: Bool { get }
    var model: DialogueMenuModel { get }
    var snapshot: DialogueControlSnapshot { get }
    var speakerOrTarget: ReferenceKey? { get }
    func route(_ event: MenuInputEvent)
    /// Steps the open menu's movie, so its highlights, slides and fades run.
    func tick(now: Double)
}
