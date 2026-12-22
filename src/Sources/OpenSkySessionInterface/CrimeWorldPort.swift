public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM

/// What the world adapters use of `CrimeWorldAdapter`.
public protocol CrimeWorldPort: AnyObject {
    func run(_ commands: [CrimeCommand])
    /// Whether the test for the player's highest detection leaves `actor` out: a teammate,
    /// an actor the player commands, or one a flag keeps off the stealth meter.
    func isOffStealthMeter(_ actor: ReferenceKey) -> Bool
}
