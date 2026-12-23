public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What the world adapters use of `ActorWorldAdapter`.
public protocol ActorWorldPort: AnyObject {
    func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder?
    func combatActor(key: ReferenceKey) -> CombatActorObservation?
    func combatActors() -> [CombatActorObservation]
    func displayName(of key: ReferenceKey, base: FormID) -> String?
    /// The name a quest alias gave `key`, built over `baseName`, or nil without one.
    func questDisplayName(of key: ReferenceKey, baseName: String) -> String?
    func isInCombat(_ key: ReferenceKey) -> Bool
    /// Whether an NPC moves in its sneak stance; the player's comes from its walk.
    func isSneaking(_ key: ReferenceKey) -> Bool
    func isSprinting(_ key: ReferenceKey) -> Bool
    func nearestActorValueHolder() -> ActorValueHolder?
    func regeneratingHolders() -> [ActorValueHolder]
}
