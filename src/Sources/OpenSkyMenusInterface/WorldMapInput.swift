import simd

/// What the player's inputs ask of the world map camera, gathered until its next frame
/// (docs/skyrim/ui/world-map.md).
nonisolated public struct WorldMapInput: Equatable, Sendable {
    /// The keys pan by this share of the pan speed each frame, at any frame rate.
    static let keyStep: Float = 0.02
    /// The cursor pans sideways past this share of the way from the centre to the edge.
    static let edgeStart: Float = 0.9
    /// Degrees a mouse count turns right, at the default mouse sensitivity.
    static let mouseYaw: Float = 0.043
    /// Degrees a mouse count turns down, for a frame of one second.
    static let mousePitch: Float = 1.83
    /// Degrees a second a full stick turns, at the default stick sensitivity. The pitch is
    /// scaled by the frame time again, against a frame of a 30th of a second.
    static let stickRate: SIMD2<Float> = [58, 32]
    static let longestStickFrame: Float = 0.05

    /// The mouse turns the camera and leaves the cursor in the middle.
    public private(set) var isTurning = false
    /// From the screen centre, -1 to 1, x to the right and y up.
    public private(set) var cursor: SIMD2<Float> = .zero
    /// The view's width over its height, as the cursor last reported it.
    public private(set) var aspectRatio: Float = 1
    public var heldDirections: Set<MenuInputEvent.Direction> = []
    /// The right stick after its dead zone and response curve, y up.
    public var stick: SIMD2<Float> = .zero
    /// Zoom levels a second, positive in.
    private var zoomRate: Float = 0
    /// Mouse counts since the last frame, x to the right and y down.
    private var counts: SIMD2<Float> = .zero

    public init() {}

    /// The cursor jumps to the middle when the button goes down and when it goes up.
    public mutating func holdTurn(_ held: Bool) {
        isTurning = held
        cursor = .zero
    }

    public mutating func moveMouse(by delta: SIMD2<Float>) {
        guard isTurning else { return }
        counts += delta
    }

    /// The view's last row and column of points are its edge.
    public mutating func moveCursor(to location: SIMD2<Float>, in size: SIMD2<Float>) {
        guard !isTurning, size.x > 2, size.y > 2 else { return }
        aspectRatio = size.x / size.y
        let half = size / 2
        let offset = (location - half) / (half - 1)
        cursor = simd_clamp(SIMD2(offset.x, -offset.y), SIMD2(-1, -1), SIMD2(1, 1))
    }

    /// Wheel events, or how far a trigger is pulled this frame. Positive zooms in.
    public mutating func zoom(by amount: Float, gamepad: Bool) {
        zoomRate += amount * WorldMapCamera.zoomRate(gamepad: gamepad)
    }

    /// Applies one frame of `frameTime` seconds, then forgets the zoom and the mouse motion.
    public mutating func apply(to camera: inout WorldMapCamera, frameTime: Float, look: MapLook) {
        camera.zoom(by: zoomRate * frameTime)
        let turn = turn(frameTime: frameTime, look: look)
        camera.turn(yaw: turn.x, pitch: turn.y)
        camera.pan(by: pan(frameTime: frameTime))
        zoomRate = 0
        counts = .zero
    }

    /// Drops what waits for the next frame, while a box covers the map.
    public mutating func pause() {
        zoomRate = 0
        counts = .zero
        stick = .zero
        heldDirections = []
        cursor = .zero
    }

    /// Degrees to the right and down.
    private func turn(frameTime: Float, look: MapLook) -> SIMD2<Float> {
        let frame = min(frameTime, WorldMapCamera.longestFrame)
        let mouse = counts * SIMD2(Self.mouseYaw, Self.mousePitch * frame) * look.mouseScale
        let again = min(frameTime, Self.longestStickFrame) * 30
        let push = stick * Self.stickRate * SIMD2(1, -again) * frame * look.stickScale
        let sum = mouse + push
        return look.invertsY ? SIMD2(sum.x, -sum.y) : sum
    }

    /// Seconds of full pan speed, x to the right and y up.
    private func pan(frameTime: Float) -> SIMD2<Float> {
        let keys = heldDirections.reduce(SIMD2<Float>.zero) { $0 + $1.step } * Self.keyStep
        return keys + edgePush * frameTime
    }

    /// The direction from the centre to the cursor, in points of the screen. Its sideways
    /// part grows from the edge zone to the edge, and its other part counts only at the top
    /// and bottom edges.
    private var edgePush: SIMD2<Float> {
        let onScreen = SIMD2(cursor.x * aspectRatio, cursor.y)
        let length = simd_length(onScreen)
        guard !isTurning, length > 0 else { return .zero }
        let direction = onScreen / length
        let growth = min(max((abs(cursor.x) - Self.edgeStart) / (1 - Self.edgeStart), 0), 1)
        return SIMD2(direction.x * growth, abs(cursor.y) >= 1 ? direction.y : 0)
    }
}

/// The player's look settings as the map camera uses them; 1 is each default sensitivity.
nonisolated public struct MapLook: Equatable, Sendable {
    public var mouseScale: Float
    public var stickScale: Float
    public var invertsY: Bool

    public init(mouseScale: Float = 1, stickScale: Float = 1, invertsY: Bool = false) {
        self.mouseScale = mouseScale
        self.stickScale = stickScale
        self.invertsY = invertsY
    }
}

nonisolated extension MenuInputEvent.Direction {
    /// One step on the screen, y up.
    public var step: SIMD2<Float> {
        switch self {
        case .up: SIMD2(0, 1)
        case .down: SIMD2(0, -1)
        case .left: SIMD2(-1, 0)
        case .right: SIMD2(1, 0)
        }
    }
}
