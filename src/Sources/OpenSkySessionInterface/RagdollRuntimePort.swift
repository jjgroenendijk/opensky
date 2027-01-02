public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyPhysics

/// What the world adapters use of `RagdollRuntime`.
public protocol RagdollRuntimePort: DeathReporting {
    @discardableResult func activate(_ key: ReferenceKey, instant: Bool) -> Bool
    func addLink(_ link: PhysicsLink) -> Bool
    func addPin(_ pin: PhysicsPin) -> Bool
    func removeConstraints(_ first: PhysicsLinkEnd, _ second: PhysicsLinkEnd) -> Bool
    func reset()
    /// Brings every ragdoll to rest behind a loading screen, but leaves those `skips` names.
    func settle(skips: (ReferenceKey) -> Bool)
    func solveLinks(to loose: inout DynamicBodyWorld, frameTime: Float)
    @discardableResult func trim(to limit: Int) -> Int
    var world: RagdollWorld { get }

    func hasBody(_ end: PhysicsLinkEnd) -> Bool
    func ragdollsForConstraint(_ key: ReferenceKey) -> Bool
    func isDead(_ key: ReferenceKey) -> Bool
    @discardableResult func steerBody(
        _ index: Int, of key: ReferenceKey, velocity: SIMD3<Float>
    ) -> Bool
    func scaleGravity(of key: ReferenceKey, by scale: Float, bones: [String: Float])
}
