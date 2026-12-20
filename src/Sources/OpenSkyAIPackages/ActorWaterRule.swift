// Which water triangles an actor's path may enter, from its race's walk, swim, and fly flags,
// its package, and its fight (docs/skyrim/ai/navigation.md#search).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

nonisolated public enum ActorWaterRule: Sendable {
    public static func access(
        race: Race.Flags, packageAllowsSwimming: Bool, isFighting: Bool, isFleeing: Bool
    ) -> NavigationWaterAccess {
        guard race.contains(.walks) else { return .waterOnly }
        if race.contains(.flies) {
            return .walksAndSwims
        }
        let swims = CombatSwimRule.entersWater(
            race: race, isFighting: isFighting, isFleeing: isFleeing
        ) ?? (race.contains(.swims) && packageAllowsSwimming)
        return swims ? .walksAndSwims : .landOnly
    }
}
