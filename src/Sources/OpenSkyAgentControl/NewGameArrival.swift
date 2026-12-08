// Whether a new game started over the socket has arrived, read from a `state menu` and a
// `state frame` reply. A recording starts only once the loading cover and any screen fade
// are gone, so it holds no load and its last frame shows the world.

nonisolated public enum NewGameArrival: Equatable, Sendable {
    /// The main menu is still open; a press of accept may still be needed.
    case onTitle
    /// A menu, the loading cover, or a screen fade still hides the world.
    case loading
    case arrived

    /// `cartRide` also waits for the HUD's cart mode, which the opening ride turns on.
    /// `frame` is the `state frame` result; its `screenFade` cover must be 0.
    public init(menu: AgentJSON, frame: AgentJSON, cartRide: Bool) {
        let open = menu["open"]?.arrayValue?.compactMap(\.stringValue) ?? []
        if open.contains("Main Menu") {
            self = .onTitle
            return
        }
        let covering = menu["loading"]?["covering"]?.boolValue ?? false
        let cartMode = menu["hud"]?["cartMode"]?.boolValue ?? false
        let faded = (frame["screenFade"]?["cover"]?.doubleValue ?? 0) > 0
        self = open.isEmpty && !covering && !faded && (!cartRide || cartMode)
            ? .arrived : .loading
    }
}
