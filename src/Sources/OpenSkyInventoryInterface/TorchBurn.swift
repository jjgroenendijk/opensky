// A carried light burns down only in the player's hand. Its time starts full each time it is
// equipped, drops by the frame time in the player's update, and at 0 the light is put away
// and one is removed, with no message. See docs/formats/lighting.md.

public import OpenSkyFormatsESM

/// The light the player holds and the seconds it has left.
nonisolated public struct TorchBurn: Equatable, Sendable {
    public private(set) var item: FormID?
    public private(set) var secondsLeft: Float = 0

    public init() {}

    /// What one frame asks for.
    public enum Step: Equatable, Sendable {
        case none
        /// The light ran out: unequip it and remove one.
        case burnedOut(FormID)
    }

    /// `held` is the burning light the player holds now with its full time, or nil.
    public mutating func advance(held: (item: FormID, seconds: Float)?, delta: Float) -> Step {
        guard let held else {
            item = nil
            return .none
        }
        if item != held.item {
            item = held.item
            secondsLeft = held.seconds
        }
        guard secondsLeft >= 0 else { return .none }
        secondsLeft -= delta.isFinite ? max(delta, 0) : 0
        guard secondsLeft <= 0 else { return .none }
        item = nil
        return .burnedOut(held.item)
    }
}
