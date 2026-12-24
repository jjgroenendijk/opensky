// The sneak eye, or stealth meter, of the player.
// See docs/skyrim/ui/hud.md#the-sneak-eye.

/// How open the eye is, from 0 (hidden) to 100 (detected). It moves once per frame.
nonisolated public struct SneakEye: Equatable, Sendable {
    public static let open = 100
    /// Each frame closes this share of the way to the target, in tenths.
    static let tenthsPerFrame = 3

    /// The moment the moving eye reaches one of its ends.
    public enum Arrival: Equatable, Sendable {
        case hidden
        case detected
    }

    /// The shown value, or nil while the eye does not show.
    public private(set) var shown: Int?
    /// Where the eye moves to.
    public private(set) var target = 0

    public init() {}

    /// One frame toward `target`, or nil to hide the eye. An eye that starts to show jumps
    /// to its target and arrives nowhere.
    public mutating func advance(toward target: Int?) -> Arrival? {
        guard let target else {
            shown = nil
            return nil
        }
        self.target = target
        guard let last = shown else {
            shown = target
            return nil
        }
        let step = (target - last) * Self.tenthsPerFrame / 10
        let next = step == 0 ? target : last + step
        shown = next
        guard next != last else { return nil }
        return switch next {
        case 0: .hidden
        case Self.open: .detected
        default: nil
        }
    }
}
