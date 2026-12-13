import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics

/// Holds the per-actor reads one movement step asks for again and again. A race or a
/// speed set does not change inside one step, and each read walks the actor's template
/// chain, so the step reads each actor once.
final class NPCFrameLookups {
    private var pushable: [ReferenceKey: Bool] = [:]
    private var waterRaces: [ReferenceKey: WaterPushRace] = [:]
    private var speeds: [ReferenceKey: ActorMovementSpeeds] = [:]

    func isPushable(_ actor: ReferenceKey, read: (ReferenceKey) -> Bool) -> Bool {
        if let known = pushable[actor] { return known }
        let value = read(actor)
        pushable[actor] = value
        return value
    }

    func waterPushRace(
        _ actor: ReferenceKey, read: (ReferenceKey) -> WaterPushRace
    ) -> WaterPushRace {
        if let known = waterRaces[actor] { return known }
        let value = read(actor)
        waterRaces[actor] = value
        return value
    }

    func movementSpeeds(
        _ actor: ReferenceKey, read: (ReferenceKey) -> ActorMovementSpeeds
    ) -> ActorMovementSpeeds {
        if let known = speeds[actor] { return known }
        let value = read(actor)
        speeds[actor] = value
        return value
    }
}
