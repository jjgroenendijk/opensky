// Disarm: who can lose the weapon in the right hand, and the wait for the stagger that makes
// it fall. See docs/skyrim/magic/world-effects.md#disarm.

public import OpenSkyFormatsESM
import OpenSkyGameData

/// What a disarm looks at on its target.
nonisolated public struct DisarmTarget: Equatable, Sendable {
    /// The weapon in the right hand can fall: no quest item, and not flagged "can't drop".
    public var holdsLooseWeapon = false
    public var isWeaponDrawn = false
    public var isDead = false
    /// A ghost, the invulnerable flag, or the player in god mode.
    public var isInvulnerable = false
    public var isEssential = false
    public var isAttacking = false
    public var isStaggered = false

    public init() {}

    /// A shout works on a target that does not attack too.
    func canBeDisarmed(byShout: Bool) -> Bool {
        holdsLooseWeapon && isWeaponDrawn && !isDead && !isInvulnerable && !isEssential
            && (byShout || isAttacking)
    }
}

/// The targets that stagger, or will, before their weapon falls. Not saved.
struct DisarmWaits {
    static let staggerSize: Float = 1
    static let waitSeconds: Float = 10

    struct Wait {
        let target: ActorValueHolder
        let caster: ReferenceKey?
        var seconds = DisarmWaits.waitSeconds
    }

    private(set) var waits: [Wait] = []

    /// A new disarm of the same target starts its wait again.
    mutating func begin(on target: ActorValueHolder, by caster: ReferenceKey?) {
        waits.removeAll { $0.target.key == target.key }
        waits.append(Wait(target: target, caster: caster))
    }

    /// Takes out the waits whose target staggers now, and forgets the ones that ran out.
    mutating func advance(
        seconds: Float, isStaggered: (ReferenceKey) -> Bool
    ) -> [Wait] {
        let due = waits.filter { isStaggered($0.target.key) }
        let dueKeys = Set(due.map(\.target.key))
        waits = waits.compactMap { wait in
            guard !dueKeys.contains(wait.target.key), wait.seconds > seconds else { return nil }
            var wait = wait
            wait.seconds -= seconds
            return wait
        }
        return due
    }
}
