// The animation objects the player holds, by the skeleton each one hangs on.
// See docs/skyrim/animation/animation-events.md#objects-on-the-player.

public import OpenSkyRendering

nonisolated public struct PlayerHeldModels {
    /// The shown models on the third-person body.
    public var body: [RenderModel] = []
    /// The shown models on the first-person arms.
    public var arms: [RenderModel] = []
    /// An object hangs on a skeleton, shown or hidden, so the player cannot change the view.
    public var locksView = false

    public init(body: [RenderModel] = [], arms: [RenderModel] = [], locksView: Bool = false) {
        self.body = body
        self.arms = arms
        self.locksView = locksView
    }
}
