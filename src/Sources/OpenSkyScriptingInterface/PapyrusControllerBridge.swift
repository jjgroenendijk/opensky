import Foundation

/// The player's gamepad, for `Game.UsingGamepad` and `Game.ShakeController`. The app answers it.
@MainActor
public protocol PapyrusControllerBridge: AnyObject {
    /// True when the gamepad setting is on and a pad is connected.
    var usingGamepad: Bool { get }
    /// Adds one timed entry per motor; strengths run from 0 to 1.
    func shakeController(small: Float, big: Float, duration: Float)
}
