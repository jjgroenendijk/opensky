/// What happens to the camera that shows a player that is down or dead.
nonisolated public enum DownedViewChange: Equatable, Sendable {
    /// Cuts to the camera at `side`, in radians around the player. `slowsTime` is a bleedout.
    case begin(side: Float, slowsTime: Bool)
    /// Goes back to the player's own view.
    case end
    /// A load replaced the player: the own view is back at once.
    case drop
}
