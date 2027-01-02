// The bleedout of the loaded actors: who goes down at zero health, whom a hit puts into a
// plain bleedout, and who stands up again. See docs/skyrim/physics/bleedout.md.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension RagdollCoordinator {
    public func isDownedEssential(_ key: ReferenceKey) -> Bool {
        key == .player ? playerDeath.isBleedingOut : bleedout.isDown(key)
    }

    public func isBleedingOut(_ key: ReferenceKey) -> Bool {
        key == .player ? playerDeath.isBleedingOut : bleedout.contains(key)
    }

    /// An essential or protected actor at zero health.
    func goDown(_ key: ReferenceKey) -> [RagdollCommand] {
        guard !bleedout.isDown(key) else { return [] }
        let wasBleedingOut = bleedout.contains(key)
        let current = world.bleedoutHealth(of: key)?.current ?? 0
        let health = max(current, BleedoutHealth.lowest)
        let seconds = world.timesBleedout(of: key) ? deathSettings.bleedoutSeconds : nil
        guard bleedout.goDown(key, health: health, seconds: seconds) else { return [] }
        world.raiseHealth(by: health - current, of: key)
        return [wasBleedingOut ? .goDown(key) : .enterBleedout(key, isPlain: false)]
    }

    /// Starts the plain bleedout of each actor that a hit since the last step left low enough.
    func startPlainBleedouts(isDead: (ReferenceKey) -> Bool) -> [RagdollCommand] {
        let struck = struckActors.sorted()
        struckActors = []
        return struck.compactMap { key in
            guard
                key != .player, !bleedout.contains(key), !isDead(key),
                let health = world.bleedoutHealth(of: key),
                let seconds = deathSettings.plainBleedoutSeconds(of: health),
                world.canBleedOutPlainly(key),
                bleedout.startPlain(key, health: health.current, seconds: seconds)
            else { return nil }
            return .enterBleedout(key, isPlain: true)
        }
    }

    /// An actor whose cell unloaded leaves the High level, so it stands up at once.
    func recoverFromBleedout(delta: Float) -> [RagdollCommand] {
        let resident = Set(world.ragdollResidents.map(\.key))
        return bleedout.entries.keys.sorted().compactMap { key in
            guard resident.contains(key) else {
                let fillsHealth = bleedout.isDown(key)
                bleedout.remove(key)
                return .leaveBleedout(key, fillsHealth: fillsHealth)
            }
            return advanceBleedout(of: key, delta: delta)
        }
    }

    private func advanceBleedout(of key: ReferenceKey, delta: Float) -> RagdollCommand? {
        let isDown = bleedout.isDown(key)
        let isTimed = bleedout.entries[key]?.secondsLeft != nil
        let isHeld = world.blocksBleedoutRecovery(of: key)
        if isDown {
            recoverHealth(of: key, delta: delta, isHeld: isHeld)
        }
        guard let health = world.bleedoutHealth(of: key) else { return nil }
        // A death or a fall out of plain bleedout is the sweep's to decide.
        guard isDown || health.current > 0 else { return nil }
        let stands = bleedout.advance(key, by: BleedoutTracker.Step(
            seconds: delta, health: health.current,
            threshold: deathSettings.bleedoutPoints(of: health), isHeld: isHeld
        ))
        return stands ? .leaveBleedout(key, fillsHealth: isDown && isTimed) : nil
    }

    /// One step of the recovery of an actor that is down, the player too.
    public func recoverHealth(of key: ReferenceKey, delta: Float, isHeld: Bool) {
        guard let health = world.bleedoutHealth(of: key) else { return }
        world.raiseHealth(by: BleedoutHealth.lowest - health.current, of: key)
        guard !isHeld else { return }
        let share = health.thresholdShare ?? deathSettings.bleedoutThreshold
        world.refillInBleedout(
            share: deathSettings.bleedoutRefill(threshold: share, delta: delta),
            seconds: delta, of: key
        )
    }
}

extension RagdollCommand {
    /// The actor that stands up with all its health.
    var filledActor: ReferenceKey? {
        guard case .leaveBleedout(let key, fillsHealth: true) = self else { return nil }
        return key
    }
}
