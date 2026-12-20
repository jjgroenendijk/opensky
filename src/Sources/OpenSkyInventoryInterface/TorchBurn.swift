// A carried light burns down only in the player's hand. Its time starts full each time its
// model goes on the hand (equip, a swim's end, a load), drops by the frame time in the player's
// update, and at 0 the light is put away
// and one is removed, with no message. See docs/skyrim/formats/lighting.md.

public import OpenSkyFormatsESM

/// The light the player holds and the seconds it has left.
nonisolated public struct TorchBurn: Equatable, Sendable {
    public private(set) var item: FormID?
    public private(set) var secondsLeft: Float = 0
    /// True while the hand models are off for a swim; the light still burns then.
    public private(set) var handsOff = false

    public init() {}

    /// The model goes on the hand again, so the next frame starts from the full time.
    public mutating func refill() {
        item = nil
    }

    /// What one frame asks for.
    public enum Step: Equatable, Sendable {
        case none
        /// The light ran out: unequip it and remove one.
        case burnedOut(FormID)
    }

    /// `held` is the burning light the player holds now with its full time, or nil.
    /// `handsOff` is true while the player swims; its end puts the model back on.
    public mutating func advance(
        held: (item: FormID, seconds: Float)?, delta: Float, handsOff: Bool = false
    ) -> Step {
        if self.handsOff, !handsOff {
            refill()
        }
        self.handsOff = handsOff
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
