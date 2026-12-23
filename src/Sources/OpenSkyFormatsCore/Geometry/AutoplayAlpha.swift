/// The alpha of a mesh whose sequences the "autoplay" behaviour plays: `AutoPlay` once, then
/// `AutoLoop` for as long as the mesh shows (docs/skyrim/ui/loading-screens.md#mist).
nonisolated public struct AutoplayAlpha: Hashable, Sendable {
    public let play: MaterialAnimation.Track
    public let loop: MaterialAnimation.Track

    public init(play: MaterialAnimation.Track, loop: MaterialAnimation.Track) {
        self.play = play
        self.loop = loop
    }

    /// The seconds until the `End` event, which starts the loop.
    private var playSeconds: Float {
        (play.clock.stopTime - play.clock.startTime) / max(play.clock.frequency, .ulpOfOne)
    }

    /// The alpha `seconds` after the mesh appeared.
    public func value(at seconds: Float) -> Float? {
        let value = seconds < playSeconds
            ? play.value(at: seconds) : loop.value(at: seconds - playSeconds)
        return value?.x
    }
}
