/// What the world adapters use of `ShoutMachine`.
public protocol ShoutMachinePort {
    var cooldown: Float { get }
    /// The whole length of the running cooldown, in seconds.
    var cooldownTotal: Float { get }

    var wantsVoice: Bool { get }
}
