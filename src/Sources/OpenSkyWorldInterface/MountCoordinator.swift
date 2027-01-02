import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

nonisolated public enum MountCommand: Equatable, Sendable {
    /// Links the player to the mount's root, for the paired clips.
    case boardPlayer(ReferenceKey)
    /// Links the player's root to the saddle bone.
    case seatPlayer(ReferenceKey, bone: String)
    case detachPlayer
    /// Stands the player at `feet`, facing walk yaw `yaw`.
    case placePlayer(feet: SIMD3<Float>, yaw: Float)
    case raiseOnPlayer(String)
    /// The clip of the player and this mount stopped: both graphs hear `PairEnd`.
    case endPair(ReferenceKey)
    /// `tilt` is the lean of a mount that walks: its pitch and roll. Nil keeps the last one.
    case steerMount(ReferenceKey, feet: SIMD3<Float>, yaw: Float, tilt: SIMD2<Float>?)
    case reportMountEvents(ReferenceKey, [String])
    /// Gives the mount back to its packages and its graph runner.
    case releaseMount(ReferenceKey)
    /// Riding somebody else's horse is a theft, charged with no question first.
    case reportTheft(ReferenceKey)
    case refused(MountRefusal)
    /// The player has no room to get off: it stays seated and hears the failed sound.
    case refuseDismount
    /// The weapon goes away before the dismount clip.
    case putWeaponAway
    /// The mount died under the rider, which falls as a ragdoll with no push.
    case dropRider
    /// A short message on screen, such as the landing order.
    case notify(String)
    /// The ridden dragon breathes at its locked target.
    case dragonBreath(ReferenceKey, at: ReferenceKey)
    /// The mount says its line of the `DIAL` subtype, such as `FMAT`.
    case sayLine(ReferenceKey, FourCC)
    /// The mount's AI resets, which ends its fight.
    case endMountCombat(ReferenceKey)
}

nonisolated public enum MountPhase: Equatable, Sendable {
    case none
    case mounting(elapsed: Float)
    case riding
    case dismounting(elapsed: Float)

    /// The rider gets on or off.
    public var isChangingSeat: Bool {
        switch self {
        case .none, .riding: false
        case .mounting, .dismounting: true
        }
    }
}
