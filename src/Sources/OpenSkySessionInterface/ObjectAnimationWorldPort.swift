public import OpenSkyScriptingInterface
public import OpenSkyWorldInterface

/// What the world adapters use of `ObjectAnimationWorldAdapter`.
public protocol ObjectAnimationWorldPort: AnyObject, PapyrusObjectAnimationBridge {
    func answerWait(token: UInt64, fired: Bool)
    var objects: any ObjectBehaviorPort { get }
    /// Each attached reference its parent's node carried in the last step.
    var attachedMoves: [UInt32: AttachedReferenceMove] { get }
}
