// The race flags 2 rules and the Aggression the combat loop reads
// (docs/skyrim/formats/race-data.md).

import OpenSkyFormatsESM
import OpenSkyGameData

extension CombatLoopWorldPart {
    func combatFleesInsteadOfFighting(_ key: ReferenceKey) -> Bool {
        guard
            shared.world.raceBehaviourFlags(of: key).contains(.fleesInsteadOfFighting),
            let values = shared.world.actorValues(of: key),
            let aggression = values(Self.aggressionIndex),
            let confidence = values(Self.confidenceIndex)
        else { return false }
        return CombatTemperament.fleesInsteadOfFighting(
            aggression: aggression, confidence: confidence
        )
    }

    func combatAggression(of key: ReferenceKey) -> Float {
        shared.world.actorValues(of: key)?(Self.aggressionIndex) ?? 0
    }

    func combatMayStart(_ key: ReferenceKey) -> Bool {
        shared.riddenMountGate(key)?.mayStartCombat ?? true
    }

    func combatRider(of mount: ReferenceKey) -> ReferenceKey? {
        shared.riddenMountGate(mount)?.npcRider
    }
}
