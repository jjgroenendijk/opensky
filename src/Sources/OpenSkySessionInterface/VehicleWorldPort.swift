public import OpenSkyFormatsESM
public import OpenSkyScriptingInterface

/// What the world adapters use of `VehicleWorldAdapter`.
public protocol VehicleWorldPort: AnyObject, PapyrusActorAIBridge {
    func detach(_ follower: ReferenceKey)
    /// An NPC gets off its mount, with the dismount clip unless `atOnce`. False when it rides
    /// none, or is getting off already.
    @discardableResult func dismount(_ rider: ReferenceKey, atOnce: Bool) -> Bool
    /// True from the start of an NPC's dismount until it stands beside its mount.
    func isGettingOff(_ rider: ReferenceKey) -> Bool
    func leaveAllVehicles()
    func handleBodyEvent(_ name: String, from actor: ReferenceKey)
    func handleIdleAnimationEvent(_ name: String, from actor: ReferenceKey)
    var isPlayerAIDriven: Bool { get }
    /// The feed that drives the player now; nil without one.
    var playerFeed: ActorFeed? { get }
    func setSittingRotation(degrees: Float)
    func vehicleFormID(of key: ReferenceKey) -> UInt32?
    func vehicleHasBone(_ key: ReferenceKey, named bone: String) -> Bool
    /// Where a bone of the reference's live pose is in the world; nil while it loads.
    func place(ofBone bone: String, on key: ReferenceKey) -> SIMD3<Float>?
    var vehicles: any VehiclePort { get }
}
