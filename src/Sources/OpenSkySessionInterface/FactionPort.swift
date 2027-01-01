public import OpenSkyActorsInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What the world adapters use of `FactionCoordinator`.
public protocol FactionPort: AnyObject {
    associatedtype FactionRuntime: FactionRuntimePort
    associatedtype RelationshipRuntime: RelationshipRuntimePort
    func conditionResolution() -> FactionConditionResolution
    /// The profile a condition reads, also for an actor outside the loaded cells.
    func conditionProfile(of holder: ActorValueHolder) -> ActorSocialProfile?
    func hostility(of key: ReferenceKey) -> ActorHostility
    @discardableResult func join(
        _ faction: ReferenceKey,
        actor key: ReferenceKey,
        rank: Int8
    ) -> Bool
    @discardableResult func leave(_ faction: ReferenceKey, actor key: ReferenceKey) -> Bool
    func memberships(of key: ReferenceKey) -> ActorFactionState?
    func profile(of key: ReferenceKey) -> ActorSocialProfile?
    func reaction(of observer: ReferenceKey, toward target: ReferenceKey) -> ActorReaction?
    func isHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool
    var relationships: RelationshipRuntime? { get }
    var runtime: FactionRuntime? { get }
    /// The word for what the actor base `base` is to `other`, such as "Daughter".
    func associationWord(of base: FormID, to other: FormID, female: Bool) -> String?
    /// Whether a warning of `key` may start now.
    func aggroRadiusIsOn(of key: ReferenceKey) -> Bool
    func disguisePlayer(as actor: ReferenceKey?)
    func dropAbsentObservers()
    /// `key` is no longer angry with the player for a blow.
    func forgetAnger(of key: ReferenceKey)
    func setCrimeHostility(_ source: any CrimeHostilitySource)
    @discardableResult func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool
}

/// The default arguments a protocol requirement cannot carry.
extension FactionPort {}
