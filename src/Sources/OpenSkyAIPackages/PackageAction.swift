// What a procedure asks the world to do besides walking, and what the world
// answers. See docs/skyrim/ai/package-schedules.md, "Procedure machines".

import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

/// The Shout procedure's two bool parameters; a missing one is false.
nonisolated public struct ShoutPackageOptions: Equatable, Sendable {
    /// Wait while another actor stands in the line of the shout.
    public var holdsWhenBlocked = false
    /// Turn only the head; the body stays and the actor does not walk.
    public var justHeadtracks = false

    public init(holdsWhenBlocked: Bool = false, justHeadtracks: Bool = false) {
        self.holdsWhenBlocked = holdsWhenBlocked
        self.justHeadtracks = justHeadtracks
    }
}

/// One act of a procedure. The world answers each with a `PackageActionResult`.
nonisolated public enum PackageAction: Equatable, Sendable {
    /// LockDoors and UnlockDoors: the doors the actor owns in the place. No walk. With
    /// `warns`, a stranger in the cell is sent out before the doors lock.
    case setDoorsLocked(Bool, warns: Bool = true, center: SIMD3<Float>, radius: Float)
    /// Find: what matches the selector in the place, and in the actor's own inventory.
    case find(
        Package.Target, center: SIMD3<Float>, radius: Float, searchesOwnInventory: Bool = true
    )
    case activate(ReferenceKey)
    /// Acquire: the actor picks the thing up, or takes the whole count out of its holder.
    case take(PackageFind)
    /// Say: one line of the topic, spoken to the target.
    case say(topic: FormID?, to: ReferenceKey?)
    /// ForceGreet: the actor starts a conversation with the player. Nil gives its normal
    /// greeting.
    case forceGreet(topic: Package.GreetingTopic?)
    /// DialogueActivate: the actor starts a conversation with the target.
    case talk(to: ReferenceKey)
    /// Guard: start a fight with the intruder.
    case attack(ReferenceKey)
    /// UseWeapon: one attack outside a fight. `.retry` asks again until it counts.
    case useWeapon(PackageWeaponUse)
    /// The procedure of this attack ended.
    case endWeaponUse(PackageWeaponUse)
    /// UseMagic: a cast of the selected spell at the target.
    case cast(Package.Target?, at: ReferenceKey?)
    /// Shout: the selected shout at the target.
    case shout(Package.Target?, at: ReferenceKey?, options: ShoutPackageOptions)
    /// Guard: a warning starts, so draw the weapon and hold the head on the intruder.
    case threaten(ReferenceKey)
    /// The guard turns its warning to another intruder.
    case watchIntruder(ReferenceKey)
    /// Guard: a warning interval ended with the intruder in sight, so speak a trespass line.
    case warn(ReferenceKey)
    /// Guard: the warning is over. The weapon stays out when the guard attacks or takes
    /// another package.
    case endWarning(ReferenceKey, sheathes: Bool)
    /// A pursuit holds the head on its target, and lets it go after a hold.
    case lookAt(ReferenceKey)
    case endLook(ReferenceKey)
    /// The actor takes the weapons and the shield out of its hands.
    case emptyHands
    /// The actor's 3D loads without its weapons; a shield stays.
    case leaveWeaponsOut
    /// The actor takes its best weapon in hand.
    case equipBestWeapon
    /// FlightGrab at a low process level: the target dies with no killer.
    case kill(ReferenceKey)
}

/// Where the actor and the reference its procedure watches stand this tick.
nonisolated public struct PackageSenses: Equatable, Sendable {
    let actor: SIMD3<Float>
    var watched: SIMD3<Float>?
    /// How the watched reference moves, so a follower can sprint or sneak with it.
    let watchedGait: LocomotionGait?
    /// Where the other followers of the same reference stand, and the room a follower
    /// keeps from them (`fFollowSpaceBetweenFollowers`).
    var fellows: [SIMD3<Float>] = []
    var followerSpacing: Float = 0
    /// The distances of a Flee without its own.
    var flightDistances = FlightDistances.vanilla
    var isIndoors = false
    /// Whether the watched reference is in the cell of a guard's place.
    var isInsideArea = false
    /// Whether the actor is in the cell or worldspace of a guard's place.
    var isInPlaceSpace = true
    /// Whether the actor faces the watched reference closely enough to speak to it.
    var facesWatched = true
    /// Whom a guard may take for an intruder, near or not, and whom it takes now.
    var suspects: [ReferenceKey] = []
    var intruder: ReferenceKey?
    /// What a guard knows of its intruder.
    var awareness = AggroAwareness.detected
    /// The target of a FlightGrab is missing, disabled, or dead outside the clips.
    var hasLostGrabTarget = false
    /// The targets of a KeepAnEyeOn that live, in its order.
    var watchTargets: [PackageWatchedTarget] = []

    init(
        actor: SIMD3<Float>, watched: SIMD3<Float>?, watchedGait: LocomotionGait? = nil
    ) {
        self.actor = actor
        self.watched = watched
        self.watchedGait = watchedGait
    }
}
