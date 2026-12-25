import Foundation
public import OpenSkyFormatsESM
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// A feed that a script starts (docs/skyrim/scripting/condition-functions-states.md#feeding).
nonisolated public enum ActorFeed: Sendable {
    case vampire, cannibal

    /// Its children pick the bed, bedroll, or standing feed, and the standing or crouching
    /// cannibal, by the target.
    public var idleTree: String {
        self == .vampire ? "IdleVampireFeed" : "IdleCannibalFeed"
    }
}

/// What the actor AI natives reach. The app answers it.
public protocol PapyrusActorAIBridge: AnyObject {
    func evaluatePackage(_ actor: ReferenceKey)
    /// Nil `vehicle`, or the rider itself, takes the rider off its vehicle.
    func setVehicle(_ rider: ReferenceKey, vehicle: ReferenceKey?)
    func tether(_ vehicle: ReferenceKey, to horse: ReferenceKey)
    /// False when the actor cannot play the idle.
    func playIdle(_ idle: ResolvedFormID, on actor: ReferenceKey) -> Bool
    func setPlayerAIDriven(_ driven: Bool)
    /// `dependent` takes `owner`'s idle events too; false removes the link.
    func linkDependentAnimation(_ dependent: ReferenceKey, to owner: ReferenceKey, linked: Bool)
    /// Plays the idle with `target` as its Target; a paired idle plays the target's half.
    func playIdle(_ idle: ResolvedFormID, on actor: ReferenceKey, with target: ReferenceKey)
        -> Bool
    /// False when `target` does not fit the feed, or no clip can start.
    func startFeed(_ feed: ActorFeed, by actor: ReferenceKey, on target: ReferenceKey) -> Bool
    /// True while the actor plays either half of a paired kill move.
    func isInKillMove(_ actor: ReferenceKey) -> Bool
    /// Ends the actor's held walk and draws it at the transform a script wrote.
    func placeScriptMoved(_ actor: ReferenceKey, at transform: ReferenceTransformOverride)
}
