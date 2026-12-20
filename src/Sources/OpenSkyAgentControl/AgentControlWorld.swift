// The port the router drives. The app implements it over its coordinators; a
// test passes a fake. Every call runs on the main actor, between frames.

import Foundation

/// The simulation clock as an agent sees it.
nonisolated public struct AgentTimeline: Equatable, Sendable {
    /// Frames drawn since the game view started.
    public var frame: Int
    /// True while the agent holds the simulation frozen.
    public var paused: Bool
    /// Steps asked for and not yet drawn.
    public var pendingSteps: Int
    /// Simulated seconds per wall second while running.
    public var scale: Double
    /// False while queued steps run without drawing.
    public var drawing: Bool

    public init(
        frame: Int, paused: Bool, pendingSteps: Int = 0, scale: Double = 1, drawing: Bool = true
    ) {
        self.frame = frame
        self.paused = paused
        self.pendingSteps = pendingSteps
        self.scale = scale
        self.drawing = drawing
    }

    public var json: AgentJSON {
        [
            "frame": .init(frame), "paused": .bool(paused),
            "pendingSteps": .init(pendingSteps), "scale": .number(scale),
            "drawing": .bool(drawing)
        ]
    }

    /// The fastest time scale an agent may set.
    public static let maximumScale = 16.0

    /// `scale` when it is above 0 and at most `maximumScale`.
    public static func checkedScale(_ scale: Double) throws(AgentFailure) -> Double {
        guard scale > 0, scale <= maximumScale else {
            throw AgentFailure(
                .invalidArgument, "scale must be above 0 and at most \(maximumScale)"
            )
        }
        return scale
    }
}

nonisolated public struct AgentWorldStatus: Equatable, Sendable {
    /// True once the first cell is in the scene and the player can move.
    public var worldReady: Bool
    /// The main menu is open. It loads no world, so a launch on it waits for this.
    public var titleMenuOpen: Bool
    public var dataRoot: String?
    /// `game quit` was accepted and the app is closing, so a launch must not attach to it.
    public var quitting: Bool

    public init(
        worldReady: Bool, titleMenuOpen: Bool = false, dataRoot: String?, quitting: Bool = false
    ) {
        self.worldReady = worldReady
        self.titleMenuOpen = titleMenuOpen
        self.dataRoot = dataRoot
        self.quitting = quitting
    }
}

/// The game side of `input walk`.
@MainActor
public protocol AgentWalkWorld {
    /// Where the player stands and which way the view faces.
    func walkerPose() throws(AgentFailure) -> AgentWalkerPose
    /// The route from `feet` to the target over the loaded navmesh, or a straight line.
    func walkRoute(
        to target: AgentWalkTarget, from feet: SIMD3<Float>
    ) throws(AgentFailure) -> AgentWalkRoute
}

@MainActor
public protocol AgentControlWorld: AnyObject {
    var agentStatus: AgentWorldStatus { get }
    var agentTimeline: AgentTimeline { get }

    func pauseSimulation()
    func resumeSimulation()
    /// Queues `count` frames of `seconds` each. Drawn, they run one per display frame;
    /// undrawn, many per display frame.
    func requestSteps(_ count: Int, seconds: Double, drawn: Bool)
    func setTimeScale(_ scale: Double) throws(AgentFailure)

    /// Feeds a logical action into the same input path the keyboard uses.
    /// - Returns: true when the action is held until released.
    func applyInput(_ action: String, phase: AgentInputPhase) throws(AgentFailure) -> Bool
    /// Turns the view by degrees; positive yaw turns right, positive pitch looks up.
    func look(yawDegrees: Float, pitchDegrees: Float) throws(AgentFailure)
    /// The player's pose and routes, for `input walk`.
    var walker: any AgentWalkWorld { get }
    /// Moves the top menu's selection to the row with this visible label.
    func selectMenuRow(label: String) throws(AgentFailure) -> AgentJSON
    /// Moves the menu cursor to a point given as fractions of the view, origin
    /// top left. With `click`, it also presses and releases there.
    func pointMenu(x: Float, y: Float, click: Bool) throws(AgentFailure) -> AgentJSON
    /// Types into the open menu that takes text, such as the race menu's name row.
    func typeText(_ text: String) throws(AgentFailure) -> AgentJSON
    /// Turns the mouse wheel by `steps` over the open menu.
    func scrollMenu(steps: Float) throws(AgentFailure) -> AgentJSON
    /// Presses and releases one keyboard key, as a key in the game window does.
    func pressKey(_ key: String) throws(AgentFailure) -> AgentJSON

    /// A window capture waits for the next presented frame, so it may return a wait.
    func captureScreenshot(_ request: AgentScreenshotRequest) throws(AgentFailure) -> AgentHandling
    func query(_ query: AgentStateQuery) throws(AgentFailure) -> AgentJSON
    /// A teleport waits until the destination has loaded, so it may return a wait.
    func perform(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentHandling

    /// Called once per poll, so the game can diff its state into events.
    func pollEvents(_ emit: (String, [String: AgentJSON]) -> Void)
    func quitApplication()
}
