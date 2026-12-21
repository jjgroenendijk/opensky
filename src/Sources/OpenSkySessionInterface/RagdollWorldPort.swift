public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics

/// What the world adapters use of `RagdollWorldAdapter`.
public protocol RagdollWorldPort: AnyObject {
    func holder(of key: ReferenceKey) -> ActorValueHolder?
    /// The hit bodies of a loaded actor at its drawn pose, or its ragdoll's bodies while it
    /// is one. Empty without a skeleton.
    func hitBodies(of key: ReferenceKey) -> [StaticCollisionShape]
    func zeroHealthOutcome(of key: ReferenceKey, killer: ReferenceKey?) -> ZeroHealthOutcome
}
