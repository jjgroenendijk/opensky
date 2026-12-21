// What the fake world answers and records for the aggro radius rule.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// One head-look call the fake recorded.
public struct AggroLook: Hashable, Sendable {
    public let target: ReferenceKey?
    public let seconds: Float?

    public init(target: ReferenceKey?, seconds: Float?) {
        self.target = target
        self.seconds = seconds
    }
}

extension FakeCombatWorld {
    public func combatAggroRadius(of key: ReferenceKey) -> AggroRadius? {
        aggroRadii[key]
    }

    public func combatAggression(of key: ReferenceKey) -> Float {
        aggressions[key] ?? 0
    }

    public func sayCombatWarning(by key: ReferenceKey, to target: ReferenceKey) {
        warningLines.append([key, target])
    }

    public func lookCombatActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?) {
        looks[key] = AggroLook(target: target, seconds: seconds)
    }
}
