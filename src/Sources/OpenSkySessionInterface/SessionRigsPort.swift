import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyGameData
import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldState
import simd

/// The player body, the first-person arms, and their camera states. Part of `GameSessionPort`.
public protocol SessionRigsPort: AnyObject {
    associatedtype PlayerFirstPersonRig: PlayerFirstPersonRigPort
    associatedtype PlayerBody: PlayerBodyPort
    var firstPersonArmsEnabled: Bool { get set }
    var firstPersonCamera: FirstPersonCamera { get set }
    var playerBody: PlayerBody? { get }
    var playerFirstPersonRig: PlayerFirstPersonRig? { get }
    /// An animation object hangs on the player, so the player cannot change the view.
    var isViewLocked: Bool { get }
    /// The point the third-person camera orbits, above the player's feet.
    func thirdPersonPivot(feet: SIMD3<Float>) -> SIMD3<Float>
}
