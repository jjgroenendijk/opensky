// The seams scripts reach combat through. `CombatLoopRuntime` and
// `RagdollRuntime` conform, and the composition root hands them over as these
// protocols.

public import OpenSkyActorsInterface
public import OpenSkyFormatsESM

/// Starting, stopping, and reading an actor's fight.
@MainActor
public protocol CombatControlling: AnyObject {
    /// What `key` is doing in a fight right now.
    func activity(of key: ReferenceKey) -> ActorCombatActivity

    /// Who `key` fights now, or nil.
    func combatTarget(of key: ReferenceKey) -> ReferenceKey?

    /// Starts `actor` fighting `target`. Returns true when it was not already.
    @discardableResult
    func startCombat(_ actor: ReferenceKey, with target: ReferenceKey) -> Bool

    /// Stops `actor` fighting. Returns true when it was fighting.
    @discardableResult
    func stopCombat(_ actor: ReferenceKey) -> Bool

    /// Stops `actor` fighting, and every group forgets it as a target.
    func stopCombatAlarm(_ actor: ReferenceKey)
}

/// How a death differs from the usual one.
nonisolated public struct DeathManner: OptionSet, Sendable {
    /// `KillSilent`: the story manager hears no kill event.
    public static let silent = Self(rawValue: 1)
    /// The victim falls as a ragdoll at once, so it is dead in the same step.
    public static let straightToRagdoll = Self(rawValue: 2)

    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Turning an actor whose health reached zero into a dead one.
@MainActor
public protocol DeathReporting: AnyObject {
    /// Marks `key` dead, crediting `killer`.
    ///
    /// - Returns: true when this call is what killed the actor.
    @discardableResult
    func noteZeroHealth(
        of key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Bool

    /// Stops simulating the body of `key`, which `Reset` puts back on its feet.
    func removeRagdoll(_ key: ReferenceKey)
}

extension DeathReporting {
    /// Marks `key` dead with no killer named.
    @discardableResult
    public func noteZeroHealth(of key: ReferenceKey) -> Bool {
        noteZeroHealth(of: key, killer: nil)
    }

    /// Marks `key` dead in the usual way.
    @discardableResult
    public func noteZeroHealth(of key: ReferenceKey, killer: ReferenceKey?) -> Bool {
        noteZeroHealth(of: key, killer: killer, manner: [])
    }
}
