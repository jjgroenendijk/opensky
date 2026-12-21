public import OpenSkyAudio
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// What the world adapters use of `ControllerRumble`.
public protocol ControllerRumblePort: AnyObject {
    var lastRumble: ShoutRumble? { get }
    func shout(words: Int)
    var soundMotors: SoundRumble { get }
    func weapon(_ rumble: Weapon.Rumble)
    /// The pain reaction's buzz on the right motor.
    func pain(strength: Float, seconds: Float)
    /// The buzz of a weapon hit on or by the player.
    func weaponHit(_ rumble: HitRumble)
    var lastRumbleCause: String? { get }

    func follow(_ motors: SoundRumble)
}
