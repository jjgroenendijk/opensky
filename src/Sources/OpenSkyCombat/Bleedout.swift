// The actors in bleedout: who is down as an essential actor, who is in plain bleedout, and
// when each stands up. Pure. See docs/skyrim/physics/bleedout.md.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM

nonisolated struct BleedoutTracker: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        var isPlain: Bool
        /// Nil for an essential actor that only its health raises.
        var secondsLeft: Float?
        /// The health at the last step, to tell a rise from a drop.
        var health: Float
    }

    struct Step {
        let seconds: Float
        let health: Float
        /// The health a plain bleedout ends at.
        let threshold: Float
        let isHeld: Bool
    }

    private(set) var entries: [ReferenceKey: Entry] = [:]

    func contains(_ key: ReferenceKey) -> Bool {
        entries[key] != nil
    }

    func isDown(_ key: ReferenceKey) -> Bool {
        entries[key]?.isPlain == false
    }

    /// Puts an essential or protected actor down, out of a plain bleedout too. False when it
    /// is down already.
    mutating func goDown(_ key: ReferenceKey, health: Float, seconds: Float?) -> Bool {
        guard !isDown(key) else { return false }
        entries[key] = Entry(isPlain: false, secondsLeft: seconds, health: health)
        return true
    }

    /// Starts a plain bleedout. False when the actor already bleeds out.
    mutating func startPlain(_ key: ReferenceKey, health: Float, seconds: Float) -> Bool {
        guard entries[key] == nil else { return false }
        entries[key] = Entry(isPlain: true, secondsLeft: seconds, health: health)
        return true
    }

    mutating func remove(_ key: ReferenceKey) {
        entries[key] = nil
    }

    /// Ages `key` by `step` and says whether it stands up now. An actor that stands leaves
    /// the tracker. A `held` one stays down, and its time does not run.
    mutating func advance(_ key: ReferenceKey, by step: Step) -> Bool {
        guard var entry = entries[key] else { return false }
        let (health, isHeld) = (step.health, step.isHeld)
        let seconds = step.seconds.isFinite && !isHeld ? max(step.seconds, 0) : 0
        entry.secondsLeft = entry.secondsLeft.map { $0 - seconds }
        let healed = entry.isPlain
            ? health >= step.threshold : Self.stands(health, from: entry.health)
        let stands = !isHeld && (healed || (entry.secondsLeft ?? 1) <= 0)
        // A rise while the recovery is held still counts once a script lets the actor go.
        entry.health = isHeld ? min(entry.health, health) : health
        entries[key] = stands ? nil : entry
        return stands
    }

    /// An essential actor stands when its health rises and is then 1 or more.
    static func stands(_ health: Float, from before: Float) -> Bool {
        health >= 1 && health > before
    }
}
