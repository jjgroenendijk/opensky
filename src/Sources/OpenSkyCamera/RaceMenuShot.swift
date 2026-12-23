// The race menu camera from frame to frame: which framing it shows, the glide it is in, and
// the way back when the menu closes. See docs/skyrim/ui/race-menu.md#glides.

nonisolated public struct RaceMenuShot: Equatable, Sendable {
    /// The player's facing when the menu opened. Read once, because the framed pose turns
    /// the view and would move the shot every frame.
    public let facingYaw: Float
    public private(set) var lastPose: RaceMenuCamera.Pose
    private var framing: RaceMenuCamera.Framing
    /// Nil while the camera stands on its framing after a reload, with no glide.
    private var glide: RaceMenuCameraGlide?
    private var modelReloads: Int
    private var isGoingBack = false

    /// `player` is the pose the menu found, `modelReloads` how often it reloaded the player's
    /// model so far.
    public init(
        from player: RaceMenuCamera.Pose, framing: RaceMenuCamera.Framing, modelReloads: Int,
        at now: Double
    ) {
        facingYaw = player.yaw
        lastPose = player
        self.framing = framing
        self.modelReloads = modelReloads
        glide = RaceMenuCameraGlide(from: player, startTime: now)
    }

    /// One frame of the open menu. Another framing starts a glide; a reloaded model snaps the
    /// camera to the framing it shows.
    public mutating func show(
        _ framing: RaceMenuCamera.Framing, of subject: RaceMenuCamera.Subject,
        modelReloads: Int, at now: Double
    ) {
        if framing != self.framing {
            self.framing = framing
            glide = RaceMenuCameraGlide(from: lastPose, startTime: now)
        }
        if modelReloads != self.modelReloads {
            self.modelReloads = modelReloads
            glide = nil
        }
        let target = RaceMenuCamera.pose(framing, subject: subject)
        lastPose = glide?.pose(to: target, at: now) ?? target
    }

    /// One frame of the way back to the stored pose. False once the glide has ended.
    public mutating func goBack(to stored: RaceMenuCamera.Pose, at now: Double) -> Bool {
        if !isGoingBack {
            isGoingBack = true
            glide = RaceMenuCameraGlide(from: lastPose, startTime: now)
        }
        guard let glide, !glide.isDone(at: now) else { return false }
        lastPose = glide.pose(to: stored, at: now)
        return true
    }
}
