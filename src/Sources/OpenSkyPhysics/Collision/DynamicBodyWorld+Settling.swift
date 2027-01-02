// Bodies settle behind a loading screen, so the player finds the world at rest.
// See docs/skyrim/physics/rest.md#settling-behind-a-loading-screen.

nonisolated public enum BodyArrival: String, Equatable, Sendable {
    /// The bodies stand still until every cell around the player is in.
    case waiting
    /// They settled in this tick.
    case settled
}

/// How long the game runs the physics before the player sees the world.
nonisolated enum BodySettling {
    static let seconds: Float = 4

    static var stepCount: Int {
        Int((seconds / PhysicsStep.fixedTimeStep).rounded())
    }
}

nonisolated extension DynamicBodyWorld {
    /// A loading screen covers the player's move, so the bodies settle before it ends.
    public mutating func beginArrival() {
        arrival = .waiting
    }

    /// Settles the bodies once the world is whole.
    /// - Returns: false when nothing settles, so the bodies step as on any other tick.
    public mutating func advanceArrival(isWorldWhole: Bool, in world: DynamicStepWorld) -> Bool {
        guard arrival == .waiting else {
            arrival = nil
            return false
        }
        if isWorldWhole {
            settle(in: world)
            arrival = .settled
        }
        return true
    }

    /// Runs the bodies for four seconds and puts them all to rest. None rests during the run,
    /// and one that skips it stands like a wall.
    mutating func settle(in world: DynamicStepWorld) {
        var unmoved: [Int: DynamicBody] = [:]
        for index in bodies.indices where !bodies[index].isAnchor {
            guard bodies[index].definition.skipsSettling else {
                bodies[index].wake()
                wasSleeping.remove(bodies[index].key)
                continue
            }
            unmoved[index] = bodies[index]
            bodies[index].definition.becomeImmovable()
            bodies[index].putToRest()
        }
        let walls = unmoved.keys.map { ($0, bodies[$0]) }
        if unmoved.count < bodyCount {
            prepareSteps()
            for _ in 0 ..< BodySettling.stepCount {
                for index in bodies.indices {
                    bodies[index].rest = BodyRest()
                }
                beginPinFrame(PhysicsStep.fixedTimeStep)
                lastStats = step(in: world, timeLeft: 0)
                for (index, wall) in walls {
                    bodies[index] = wall
                }
            }
        }
        for index in bodies.indices {
            bodies[index] = unmoved[index] ?? bodies[index]
            bodies[index].putToRest()
        }
        recordSettled()
        noteMovedObjects()
    }
}
