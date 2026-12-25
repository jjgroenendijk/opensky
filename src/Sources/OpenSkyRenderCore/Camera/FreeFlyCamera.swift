// Free-fly camera: a Z-up pose (position, yaw, pitch) that gives a view matrix and
// integrates input. Pure math, so it is unit-testable; the view layer hands it a
// `CameraInput` each frame. See docs/opensky/camera/free-fly-camera.md.

import OpenSkyFormatsCore
public import simd

/// One frame of camera input, already resolved to axis magnitudes. Movement
/// axes are in [-1, 1]; look deltas are raw pointer deltas in points (the
/// camera applies its own sensitivity/sign). `dt` is seconds since the last
/// update. Pure value — the view layer fills it from NSEvents.
nonisolated public struct CameraInput: Sendable {
    /// Along the view forward vector (+1 = W, -1 = S).
    public var moveForward: Float = 0
    /// Along the horizontal right vector (+1 = D, -1 = A).
    public var moveRight: Float = 0
    /// Along world up +Z (+1 = E/up, -1 = Q/down).
    public var moveUp: Float = 0
    /// Pointer delta, points, +x = pointer moved right.
    public var lookRight: Float = 0
    /// Pointer delta, points, +y = pointer moved up (view looks up).
    public var lookUp: Float = 0
    /// Shift held -> speed boost. In walk mode the Run key, which flips `alwaysRun`.
    public var boost = false
    /// The Toggle Always Run state. Walk mode only: the fly camera reads `boost`.
    public var alwaysRun = false
    /// Sprint key held. Walk mode only; fly mode ignores it.
    public var sprint = false
    /// Sneak mode, a toggle rather than a held key, so the value is the state
    /// the toggle currently sits in and not an edge.
    public var sneak = false
    /// One-shot jump request, latched by the input state until a frame drains it.
    public var jump = false
    /// The jump button as a level: a flying mount's lock can hold only while it is down.
    public var jumpHeld = false
    /// The Toggle POV key went down, and went up, since the last frame; one-shot edges.
    public var pointOfViewPressed = false
    public var pointOfViewReleased = false
    /// Mouse wheel steps since the last frame; positive zooms in.
    public var zoomSteps: Float = 0
    /// One-shot attack request, latched like jump. Walk mode only; fly mode ignores it.
    public var attack = false
    /// The attack button as a level, not an edge: melee reads `attack` (a press), archery
    /// reads this (a hold).
    public var attackHeld = false
    /// Block key held, a level rather than an edge — the melee runtime raises
    /// `blockStart` and `blockStop` on the changes.
    public var block = false
    /// One-shot draw/sheath request. One binding for both directions, because
    /// vanilla binds one key and the graph knows which way it is going.
    public var toggleWeaponDrawn = false
    /// Shout key held, a level: a tap shouts one word, a longer hold more.
    public var shout = false
    /// Seconds elapsed since the previous update.
    public var dt: Float = 0

    public init(
        moveForward: Float = 0,
        moveRight: Float = 0,
        moveUp: Float = 0,
        lookRight: Float = 0,
        lookUp: Float = 0,
        boost: Bool = false,
        sprint: Bool = false,
        sneak: Bool = false,
        jump: Bool = false,
        pointOfViewPressed: Bool = false,
        attack: Bool = false,
        attackHeld: Bool = false,
        block: Bool = false,
        toggleWeaponDrawn: Bool = false,
        shout: Bool = false,
        dt: Float = 0
    ) {
        self.moveForward = moveForward
        self.moveRight = moveRight
        self.moveUp = moveUp
        self.lookRight = lookRight
        self.lookUp = lookUp
        self.boost = boost
        self.sprint = sprint
        self.sneak = sneak
        self.jump = jump
        self.pointOfViewPressed = pointOfViewPressed
        self.attack = attack
        self.attackHeld = attackHeld
        self.block = block
        self.toggleWeaponDrawn = toggleWeaponDrawn
        self.shout = shout
        self.dt = dt
    }

    /// Whether the body runs: the Run key flips the Toggle Always Run state.
    public var isRunning: Bool {
        boost != alwaysRun
    }

    /// This input with every move and action dropped. The view still turns and the
    /// camera mode still cycles, because paralysis holds the body, not the camera.
    public var holdingStill: CameraInput {
        CameraInput(
            lookRight: lookRight,
            lookUp: lookUp,
            sneak: sneak,
            pointOfViewPressed: pointOfViewPressed,
            dt: dt
        ).releasingPointOfView(pointOfViewReleased, zoomSteps: zoomSteps)
    }

    /// This input with no walk and no jump, for a player that the game drives.
    public var standingStill: CameraInput {
        var input = self
        input.moveForward = 0
        input.moveRight = 0
        input.moveUp = 0
        input.sprint = false
        input.jump = false
        return input
    }

    func releasingPointOfView(_ released: Bool, zoomSteps: Float) -> CameraInput {
        var input = self
        input.pointOfViewReleased = released
        input.zoomSteps = zoomSteps
        return input
    }
}

/// Camera pose + free-fly integration. Yaw rotates about world +Z (0 -> +X
/// east, +pi/2 -> +Y north); pitch elevates the view (+ looks up), clamped shy
/// of straight up/down so the view direction never aligns with world up (that
/// degenerates `lookAt`). Conventions: docs/skyrim/world/coordinates.md.
nonisolated public struct FreeFlyCamera: Sendable {
    public var position: SIMD3<Float>
    public var yaw: Float
    public var pitch: Float
    /// Radians the view turns about its line of sight, positive tipping the top to the
    /// right; only a seat on a tilted vehicle sets it (docs/skyrim/camera/vehicle-camera.md).
    public var roll: Float = 0

    /// Pitch limit (~89 deg): keeps forward off the world-up axis so the view
    /// basis stays well-conditioned.
    public static let maxPitch = MatrixMath.radians(fromDegrees: 89)

    /// Base translation speed. Skyrim exterior cell = 4096 units; ~1800
    /// units/s crosses one in ~2.3 s — seconds, not minutes
    /// (docs/skyrim/world/coordinates.md scale).
    public static let baseSpeed: Float = 1800

    /// Shift multiplier over `baseSpeed`.
    public static let boostMultiplier: Float = 3.5

    /// Radians of look per point of pointer motion.
    public static let lookSensitivity: Float = 0.0025

    public static let worldUp = SIMD3<Float>(0, 0, 1)

    public init(position: SIMD3<Float>, yaw: Float, pitch: Float) {
        self.position = position
        self.yaw = yaw
        self.pitch = Self.clampPitch(pitch)
    }

    /// Seeds the pose from a framing `SceneCamera` so the free-fly view starts
    /// exactly where the injected camera framed the scene. Forward =
    /// eye -> target; yaw/pitch are recovered from it (degenerate straight-down
    /// framing falls back to yaw 0).
    public init(framing camera: SceneCamera) {
        let direction = camera.target - camera.eye
        let length = simd_length(direction)
        let forward = length > .ulpOfOne ? direction / length : SIMD3<Float>(1, 0, 0)
        position = camera.eye
        yaw = atan2f(forward.y, forward.x)
        pitch = Self.clampPitch(asinf(max(-1, min(1, forward.z))))
    }

    /// Unit view direction from yaw/pitch (Z-up world space).
    public var forward: SIMD3<Float> {
        let cosPitch = cosf(pitch)
        return SIMD3<Float>(cosPitch * cosf(yaw), cosPitch * sinf(yaw), sinf(pitch))
    }

    /// Horizontal right vector (strafing stays level regardless of pitch).
    /// Matches `cross(forward, worldUp)` for level forward: yaw 0 -> (0,-1,0).
    public var right: SIMD3<Float> {
        SIMD3<Float>(sinf(yaw), -cosf(yaw), 0)
    }

    /// Right-handed view matrix looking down the forward vector, world up +Z.
    public func viewMatrix() -> float4x4 {
        MatrixMath.lookAt(eye: position, target: position + forward, up: up)
    }

    /// The view's up: world up tipped by `roll` about the line of sight.
    public var up: SIMD3<Float> {
        guard roll != 0 else { return Self.worldUp }
        let sight = forward
        let level = simd_normalize(simd_cross(right, sight))
        return level * cosf(roll) + right * sinf(roll)
    }

    /// Takes yaw, pitch, and roll from a view whose `forward` and `up` are given.
    public mutating func face(forward sight: SIMD3<Float>, up wanted: SIMD3<Float>) {
        yaw = atan2f(sight.y, sight.x)
        pitch = Self.clampPitch(asinf(min(max(sight.z, -1), 1)))
        // With no roll, `up` is world up, which is not square to a pitched view.
        let level = simd_normalize(simd_cross(right, forward))
        roll = atan2f(simd_dot(wanted, right), simd_dot(wanted, level))
    }

    /// Rotates the view by a pointer delta. Pointer right turns the view right
    /// (yaw decreases in this right-handed Z-up basis); pointer up raises pitch.
    /// Pitch is clamped.
    public mutating func applyLook(lookRight: Float, lookUp: Float) {
        yaw -= lookRight * Self.lookSensitivity
        pitch = Self.clampPitch(pitch + lookUp * Self.lookSensitivity)
    }

    /// Translates along forward/right/world-up by the input axes for `dt`
    /// seconds. Combined direction is normalized so diagonal motion is not
    /// faster; Shift applies the boost multiplier.
    public mutating func applyMove(
        _ axes: (forward: Float, right: Float),
        up: Float,
        boost: Bool,
        dt: Float
    ) {
        let direction = forward * axes.forward + right * axes.right + Self.worldUp * up
        let magnitude = simd_length(direction)
        guard magnitude > .ulpOfOne else { return }
        let speed = Self.baseSpeed * (boost ? Self.boostMultiplier : 1)
        position += direction / magnitude * speed * dt
    }

    /// Applies one input frame: look first (so movement uses the new heading),
    /// then translation.
    public mutating func update(_ input: CameraInput) {
        applyLook(lookRight: input.lookRight, lookUp: input.lookUp)
        applyMove(
            (input.moveForward, input.moveRight),
            up: input.moveUp,
            boost: input.boost,
            dt: input.dt
        )
    }

    /// Keeps pitch short of straight up and down, where `lookAt` degenerates. Internal,
    /// so the dialogue camera stays inside the same bound.
    public static func clampPitch(_ pitch: Float) -> Float {
        max(-maxPitch, min(maxPitch, pitch))
    }
}
