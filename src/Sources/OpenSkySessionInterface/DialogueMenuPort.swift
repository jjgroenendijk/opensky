public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

/// What the world adapters use of `DialogueMenuController`.
public protocol DialogueMenuPort: AnyObject {
    associatedtype DialogueMenuModel: DialogueMenuModelPort
    func begin(with speaker: ReferenceKey)
    /// Opens the conversation with `topic`, or with the speaker's normal greeting when it is
    /// nil or has no response that passes.
    func forceGreet(from speaker: ReferenceKey, topic: Package.GreetingTopic?)
    /// The actor that gets up from its seat before its conversation opens.
    var heldSpeaker: ReferenceKey? { get }
    /// Tries the held conversation again, or drops it when the player is too far away.
    func retryHeldConversation(playerDistance: Float?)
    func dropHeldConversation()
    /// The session closes the menu: `.leaving` when the player was moved away, else `.dismissed`.
    func close(_ close: ConversationClose)
    /// A barter, gift, or container menu over the conversation closed: the line that sounds is
    /// cut, and the conversation goes on with its next part.
    func menuAboveClosed()
    var isOpen: Bool { get }
    var model: DialogueMenuModel { get }
    var snapshot: DialogueControlSnapshot { get }
    var speakerOrTarget: ReferenceKey? { get }
    func route(_ event: MenuInputEvent)
    func route(_ event: MenuPointerEvent)
    /// Steps the open menu's movie, so its highlights, slides and fades run.
    func tick(now: Double)
}
