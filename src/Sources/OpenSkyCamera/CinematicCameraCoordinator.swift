// Kill cams and camera shake: picks a shot sequence through the camera paths,
// plays it over the player's view with the shot's world time scale, and adds
// script shakes on top. See docs/skyrim/camera/kill-cam.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// What the cinematic camera needs from the app.
public protocol CinematicCameraWorld: AnyObject {
    var cameraPaths: CameraPathStore? { get }
    func cameraConditionContext() -> ConditionContext
    /// The weapon and free-space facts the path conditions read for this pair.
    /// `projectile` is the live shot a ranged kill cam follows, or nil for a melee kill.
    func cameraShotFacts(
        attacker: ReferenceKey, target: ReferenceKey?, projectile: Int?
    ) -> CameraConditionResolution
    /// The camera track in a CAMS model, or nil when the model has none.
    func cameraTrack(model: String) -> NIFCameraTrack?
    /// Where an actor stands and faces, or nil when it is not loaded.
    func cinematicAnchor(of key: ReferenceKey) -> CinematicAnchor?
    var playerPosition: SIMD3<Float>? { get }
    @discardableResult
    func startImageSpaceModifier(_ key: ReferenceKey) -> Bool
    /// Where a projectile in flight is and faces; nil once its impact is resolved.
    func cinematicProjectileAnchor(_ id: Int) -> CinematicAnchor?
    func cinematicTargetIsDead(_ key: ReferenceKey) -> Bool
}

extension CinematicCameraWorld {
    public func cinematicProjectileAnchor(_: Int) -> CinematicAnchor? {
        nil
    }

    public func cinematicTargetIsDead(_: ReferenceKey) -> Bool {
        true
    }
}

public final class CinematicCameraCoordinator {
    /// The longest real step one frame advances a shot by, so a stall does not skip it.
    public static let longestFrameSeconds = 0.1
    /// A shot with a target percent ends when the camera comes this close to its aim point.
    static let aimReachedDistance: Float = 25
    public let settings: KillCamSettings
    public private(set) var player: CinematicShotPlayer?
    public private(set) var attacker: ReferenceKey?
    public private(set) var target: ReferenceKey?
    public private(set) var lastSelection = CameraShotSelection.none
    /// Why the last kill cam played or did not.
    public private(set) var lastOutcome: String?
    public private(set) var shake: CameraShake?
    public private(set) var time: Double = 0
    public private(set) var playedCount = 0
    /// Shot changes since launch that glided, and those that cut.
    public private(set) var shotGlides = 0
    public private(set) var shotCuts = 0
    /// The projectile a ranged kill cam follows, until its impact.
    public private(set) var projectile: Int?
    /// Targets whose kill cam was decided at a release, so their death starts no second one.
    public private(set) var rangedTargets: Set<ReferenceKey> = []
    private var shotSeconds: Double = 0
    private var totalSeconds = KillCamLimits.fallbackSeconds
    private var isRangedShot = false
    private var glide: KillCamGlide
    private var stageIndex = 0
    private var lastEye: SIMD3<Float>?
    /// A shot change waits to be counted as a glide or a cut.
    private var countsShotChange = false
    /// Frames the followed projectile has flown, and whether it came near the target.
    private var flightFrames = 0
    private var projectileNearTarget = false
    private var random = ConditionRandom()
    weak let world: (any CinematicCameraWorld)?

    public init(world: any CinematicCameraWorld, settings: KillCamSettings = KillCamSettings()) {
        self.world = world
        self.settings = settings
        glide = Self.glide(settings)
    }

    private static func glide(_ settings: KillCamSettings) -> KillCamGlide {
        KillCamGlide(
            minimumDistance: settings.glideMinimumDistance,
            defaultSeconds: Double(settings.glideSeconds)
        )
    }

    /// Whether the camera is gliding between two shots.
    public var isGliding: Bool {
        isPlaying && glide.isGliding
    }

    public var isPlaying: Bool {
        player.map { !$0.isFinished } ?? false
    }

    /// Picks and starts a kill cam on `target`. `force` skips the odds and the
    /// last-enemy rule, for state reads.
    @discardableResult
    public func playKillCam(
        attacker: ReferenceKey, target: ReferenceKey, remainingHostiles: Int, force: Bool = false
    ) -> Bool {
        guard
            force || KillCamTrigger.shouldPlay(
                settings: settings, remainingHostiles: remainingHostiles, random: &random
            )
        else {
            return note("no kill cam: odds or other enemies left")
        }
        return startKillCam(attacker: attacker, target: target, projectile: nil)
    }

    private func startKillCam(
        attacker: ReferenceKey, target: ReferenceKey, projectile shot: Int?
    ) -> Bool {
        guard
            let world,
            let store = world.cameraPaths else { return note("no camera paths loaded") }
        let check = pathCheck(world, attacker: attacker, target: target, projectile: shot)
        lastSelection = CameraShotSelector(store: store, check: check).select(random: &random)
        let stages = lastSelection.sequence.map { shot in
            CinematicStage(
                shot: shot,
                track: shot.record.model.flatMap { world.cameraTrack(model: $0.path) }
            )
        }.filter { $0.duration > 0 }
        guard !stages.isEmpty else {
            return note(lastSelection.path.map {
                "the path \($0.record.editorID ?? "?") plays no kill cam: "
                    + (lastSelection.rejection ?? "it has no shot to play")
            } ?? "no camera path passed its conditions")
        }
        self.attacker = attacker
        self.target = target
        projectile = nil
        shotSeconds = 0
        totalSeconds = KillCamLimits.total(of: stages.map(\.shot))
        isRangedShot = false
        glide = Self.glide(settings)
        stageIndex = 0
        lastEye = nil
        flightFrames = 0
        projectileNearTarget = false
        player = CinematicShotPlayer(stages: stages)
        playedCount += 1
        startStageEffects()
        return note(
            "playing \(stages.count) shots from \(lastSelection.path?.record.editorID ?? "a path")"
        )
    }

    /// The release check passed for the player's shot `projectile`, which will kill `target`:
    /// the kill cam follows the projectile. The check already did the odds and the enemy count.
    @discardableResult
    public func playRangedKillCam(projectile id: Int, target: ReferenceKey) -> Bool {
        rangedTargets.insert(target)
        guard !isPlaying else { return note("a kill cam already plays") }
        guard startKillCam(attacker: .player, target: target, projectile: id) else { return false }
        projectile = id
        isRangedShot = true
        return true
    }

    /// Whether a death should leave its kill cam to the one its release decided.
    public func killCamWasDecided(for target: ReferenceKey) -> Bool {
        rangedTargets.remove(target) != nil
    }

    private func pathCheck(
        _ world: any CinematicCameraWorld, attacker: ReferenceKey, target: ReferenceKey?,
        projectile: Int?
    ) -> CameraShotSelector.Check {
        var context = world.cameraConditionContext()
        context.camera = world.cameraShotFacts(
            attacker: attacker, target: target, projectile: projectile
        )
        return CameraShotSelector.conditionCheck(
            context: context,
            attacker: attacker,
            target: target
        )
    }

    // MARK: - Shake

    /// `source` nil means the player is the source. A far source shakes less; a new shake
    /// replaces the old one.
    @discardableResult
    public func startShake(source: SIMD3<Float>?, strength: Float, duration: Float) -> Bool {
        let playerPosition = world?.playerPosition
        let distance = source.flatMap { from in playerPosition.map { simd_distance(from, $0) } }
        let scaled = CameraShake.strength(strength, atDistance: distance, settings: settings.shake)
        guard scaled > 0 else { return false }
        shake = CameraShake(
            strength: scaled, duration: Double(duration), startedAt: time, settings: settings.shake
        )
        return true
    }

    // MARK: - Frames

    /// Advances by real seconds, so a slowed world does not slow the shot.
    public func tick(realSeconds: Double) -> CinematicFrame {
        time += max(0, realSeconds)
        var pose: CinematicCameraPose?
        if var current = player, !current.isFinished {
            current.advance(realSeconds: realSeconds)
            shotSeconds += max(0, realSeconds)
            followProjectile(&current)
            player = current
            if current.isFinished || killCamEnds() {
                finish()
            } else {
                pose = framePose(&current, realSeconds: realSeconds)
                player = current
            }
        }
        if let active = shake, active.isFinished(at: time) {
            shake = nil
        }
        let timeScale = isGliding ? KillCamGlide.worldTimeScale : player?.worldTimeScale ?? 1
        return CinematicFrame(
            pose: pose,
            shake: shake?.offset(at: time) ?? .zero,
            timeScale: isPlaying ? timeScale : 1
        )
    }

    /// The shot's pose, moved along the glide, and the early end at the aim point.
    private func framePose(
        _ current: inout CinematicShotPlayer, realSeconds: Double
    ) -> CinematicCameraPose? {
        if current.stageIndex != stageIndex {
            stageIndex = current.stageIndex
            startStageEffects()
            glide.shotChanged(
                zoom: lastSelection.path?.record.zoom ?? 0,
                shot: current.currentStage?.shot.record.properties, from: lastEye
            )
            countsShotChange = lastEye != nil
        }
        guard let anchors = anchors(), let shotPose = current.pose(anchors: anchors) else {
            return nil
        }
        let eye = glide.eye(for: shotPose.eye, dt: realSeconds)
        // Counted after the first glide frame, because the distance test can turn a glide
        // into a cut there.
        if countsShotChange {
            countsShotChange = false
            if glide.isGliding {
                shotGlides += 1
            } else {
                shotCuts += 1
            }
        }
        let pose = CinematicCameraPose(
            eye: eye, lookAt: shotPose.lookAt + (eye - shotPose.eye),
            horizontalFieldOfView: shotPose.horizontalFieldOfView
        )
        lastEye = eye
        if
            let aim = current.currentStage?.aimPoint(anchors: anchors),
            simd_distance(eye, aim) < Self.aimReachedDistance
        {
            current.endStageEarly()
        }
        return pose
    }

    /// Marks the followed projectile once it comes near the target, from its second frame
    /// of flight, and ends a shot with a near distance once it is marked. A projectile whose
    /// impact is resolved is no longer followed.
    private func followProjectile(_ current: inout CinematicShotPlayer) {
        guard let id = projectile else { return }
        guard let shot = world?.cinematicProjectileAnchor(id) else {
            projectile = nil
            return
        }
        flightFrames += 1
        if
            flightFrames >= 2, let distance = current.currentStage?.nearTargetDistance,
            let aim = target.flatMap({ world?.cinematicAnchor(of: $0) })?.focus,
            simd_distance(shot.position, aim) < distance
        {
            projectileNearTarget = true
        }
        if projectileNearTarget, current.currentStage?.nearTargetDistance != nil {
            current.endStageEarly()
        }
    }

    private func anchors() -> CinematicAnchors? {
        guard
            let world, let attacker,
            let from = world.cinematicAnchor(of: attacker) else { return nil }
        return CinematicAnchors(
            attacker: from,
            target: target.flatMap { world.cinematicAnchor(of: $0) },
            projectile: projectile.flatMap { world.cinematicProjectileAnchor($0) }
        )
    }

    private func killCamEnds() -> Bool {
        KillCamLimits.ends(
            elapsed: shotSeconds, total: totalSeconds, isRanged: isRangedShot,
            targetIsDead: target.map { world?.cinematicTargetIsDead($0) ?? true } ?? true
        )
    }

    private func startStageEffects() {
        guard
            let shot = player?.currentStage?.shot,
            let modifier = shot.record.imageSpaceModifier,
            let link = world?.cameraPaths?.shots.link(modifier, from: shot), !link.isDangling
        else { return }
        world?.startImageSpaceModifier(ReferenceKey(resolved: link.target))
    }

    private func finish() {
        player = nil
        attacker = nil
        target = nil
        projectile = nil
        shotSeconds = 0
        isRangedShot = false
        lastEye = nil
        countsShotChange = false
    }

    @discardableResult
    private func note(_ text: String) -> Bool {
        lastOutcome = text
        return player != nil && text.hasPrefix("playing")
    }
}

extension CinematicCameraCoordinator {
    public func cancelKillCam() {
        guard isPlaying else { return }
        finish()
        note("kill cam cancelled: a paired clip stopped early")
    }
}
