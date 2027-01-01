public import OpenSkyConditions
public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM

/// What the world adapters use of `DialogueWorldAdapter`.
public protocol DialogueWorldPort: AnyObject {
    func conditionContext() -> ConditionContext
    func headPosition(of actor: ReferenceKey) -> SIMD3<Float>?
    /// The point a conversation with the actor turns the view to and limits the look by.
    func dialogueAimPoint(of actor: ReferenceKey) -> SIMD3<Float>?
    /// The voice type of an actor, loaded or not, and of the player.
    func voiceType(of actor: ReferenceKey) -> FormID?
    func run(_ commands: [DialogueCommand])
    func speakerLabel(for speaker: ReferenceKey) -> String
}
