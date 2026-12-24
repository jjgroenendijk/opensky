// Actors fade out when the camera comes close to them, so the camera never shows the
// inside of a body (docs/skyrim/camera/actor-camera-fade.md).

import simd

nonisolated public struct ActorCameraFade: Equatable, Sendable {
    /// An actor the sweep hits fades when the hit is nearer to the eye than this plus the
    /// bounding radius of the node that owns the body it hit.
    public static let fadeOutLimit: Float = 30
    /// The radius of the sphere swept from the pivot to the eye.
    public static let probeRadius: Float = 15
    /// The sphere at the eye that fades the player.
    public static let playerProbeRadius: Float = 20
    /// Above the player's feet, the eye drops by the player's height minus this.
    public static let playerHeightOffset: Float = 124
    /// A seated player fades while the eye is this close to its head.
    public static let seatedRadius: Float = 45
    /// Seconds a full change of the amount takes, both ways: the teleport fade times.
    public static let actorSeconds: Float = 0.5
    public static let playerSeconds: Float = 0.001
    /// The drawn alpha follows the amount at this rate, and at most `alphaPerFrame` a frame.
    public static let alphaPerSecond: Float = 1
    public static let alphaPerFrame: Float = 0.1
    /// The player is never drawn below this alpha.
    public static let playerMinimumAlpha: Float = 0.1

    /// What the current camera does with the fade.
    public enum Camera: Equatable, Sendable {
        /// Third person and the other orbit cameras: a new fade may start.
        case startsFades
        /// First person: the tests run, but no new fade starts.
        case holdsFades
        /// The free camera and camera changes: no test runs.
        case frozen
    }

    /// What the renderer has of an actor this frame.
    public enum Drawing: Equatable, Sendable {
        /// Its model is in the view, so its drawn alpha moves.
        case inView
        /// Its model is out of the view, so its drawn alpha stays where it is.
        case outOfView
        /// It has no model. The next one starts fully shown.
        case noModel
    }

    /// Everything one frame's choice reads.
    public struct Scene: Equatable, Sendable {
        public var camera: Camera
        public var eye: SIMD3<Float>
        public var pivot: SIMD3<Float>
        /// Where the camera wants the eye before a wall pushes it in. The sweep ends here.
        public var wantedEye: SIMD3<Float>
        /// The first thing but an actor that the sweep touches.
        public var blocker: Blocker?
        public var actors: [Candidate]
        public var target: Target?

        public init(
            camera: Camera, eye: SIMD3<Float>, pivot: SIMD3<Float>, actors: [Candidate],
            target: Target?
        ) {
            self.camera = camera
            self.eye = eye
            self.pivot = pivot
            wantedEye = eye
            self.actors = actors
            self.target = target
        }
    }

    /// What an actor's magic and scripts do to its drawn alpha.
    public struct Look: Equatable, Sendable {
        /// The Invisibility actor value; 100 hides the actor.
        public var invisibility: Float = 0
        /// `Actor.SetAlpha`; nil when no script set one.
        public var scriptAlpha: Float?
        /// The script asked for a fade; without one the drawn alpha jumps, and jumps again
        /// for each new model.
        public var scriptFades = false
        /// How much the body bends the light behind it, above 0 to 1; nil draws it as usual.
        /// A refracted actor is not made thin.
        public var refraction: Float?
        /// The least alpha the actor draws with: `playerMinimumAlpha` for the player.
        public var minimumAlpha: Float = 0

        public init() {}

        /// The strength an Invisibility effect gives; nil when it bends nothing. `maximum` is
        /// `fInvisibilityMaxRefraction`.
        public static func refraction(invisibility: Float, maximum: Float) -> Float? {
            guard invisibility > 0 else { return nil }
            let shown = 1 - simd_clamp(invisibility, 0, 100) / 100
            let strength = leastRefraction + (maximum - leastRefraction) * shown
            return strength > 0 ? min(strength, 1) : nil
        }

        /// `fInvisibilityMaxRefraction` in `Skyrim.esm`.
        public static let vanillaMaximumRefraction: Float = 0.5
        /// A game setting's built-in value that no vanilla plugin sets.
        private static let leastRefraction: Float = 0.01

        var alpha: Float {
            (1 - 0.01 * simd_clamp(invisibility, 0, 100)) * simd_clamp(scriptAlpha ?? 1, 0, 1)
        }
    }

    private struct Fade: Equatable {
        /// 1 shown, 0 gone.
        var amount: Float = 1
        var isFadingOut = true
        /// What the renderer draws; it follows the amount.
        var alpha: Float = 1
        var seconds: Float
        var minimumAlpha: Float
        /// The script alpha this model was last drawn with, to tell a new one.
        var scriptAlpha: Float?

        /// Not fading out, and not still fading back in.
        var isNormal: Bool {
            !isFadingOut && amount >= 1
        }

        /// Moves the drawn alpha one drawn frame towards what the amount and `look` ask for.
        mutating func follow(_ look: Look, seconds: Float) {
            let target = look.refraction != nil
                ? 1 : max(amount * look.alpha, minimumAlpha, look.minimumAlpha)
            let jumps = look.scriptAlpha != scriptAlpha && !look.scriptFades
            scriptAlpha = look.scriptAlpha
            let move = jumps
                ? 1 : min(seconds * ActorCameraFade.alphaPerSecond, ActorCameraFade.alphaPerFrame)
            alpha += max(min(target - alpha, move), -move)
        }
    }

    private var fades: [UInt32: Fade] = [:]
    private var camera = Camera.frozen
    /// The one actor the camera holds faded out.
    public private(set) var chosen: UInt32?

    public init() {}

    /// Chooses this frame's actor and steps every fade by `seconds`. A nil scene is the
    /// frozen camera. `looks` holds the actors whose magic or scripts change their alpha.
    public mutating func advance(
        scene: Scene?, looks: [UInt32: Look], seconds: Float, drawing: (UInt32) -> Drawing
    ) {
        let next = scene?.camera ?? .frozen
        // Entering or leaving the orbit cameras lets the held actor go.
        if (camera == .startsFades) != (next == .startsFades) {
            release()
        }
        camera = next
        if let scene, scene.camera != .frozen {
            pick(in: scene)
        }
        step(seconds: seconds.isFinite ? max(seconds, 0) : 0, looks: looks, drawing: drawing)
    }

    private mutating func pick(in scene: Scene) {
        let pick = Self.choose(in: scene)
        let isPlayer = pick != nil && pick == scene.target?.formID
        guard pick != chosen else {
            // First person lets a player that fades out come back.
            if scene.camera == .holdsFades, isPlayer {
                release()
            }
            return
        }
        release()
        // An actor still fading back in is tried again next frame.
        guard let pick, scene.camera == .startsFades, fades[pick]?.isNormal ?? true else { return }
        var fade = fades[pick] ?? Fade(seconds: 0, minimumAlpha: 0)
        fade.isFadingOut = true
        fade.seconds = isPlayer ? Self.playerSeconds : Self.actorSeconds
        fade.minimumAlpha = isPlayer ? Self.playerMinimumAlpha : 0
        fades[pick] = fade
        chosen = pick
    }

    /// The held actor fades back in and is forgotten.
    private mutating func release() {
        if let old = chosen {
            fades[old]?.isFadingOut = false
        }
        chosen = nil
    }

    private mutating func step(
        seconds: Float, looks: [UInt32: Look], drawing: (UInt32) -> Drawing
    ) {
        let shown = Fade(isFadingOut: false, seconds: 0, minimumAlpha: 0)
        for formID in Set(fades.keys).union(looks.keys) {
            let fade = fades[formID] ?? shown
            let look = looks[formID] ?? Look()
            var next = fade
            let change = seconds / max(fade.seconds, Self.playerSeconds)
            next.amount = next.isFadingOut
                ? max(next.amount - change, 0) : min(next.amount + change, 1)
            switch drawing(formID) {
            case .inView: next.follow(look, seconds: seconds)
            case .outOfView: break
            case .noModel:
                next.alpha = 1
                next.scriptAlpha = nil
            }
            let isDone = next.isNormal && next.alpha >= 1 && looks[formID] == nil
            fades[formID] = isDone ? nil : next
        }
    }

    /// How far each actor is drawn faded out, 0 to 1, by its reference.
    public var fadeOuts: [UInt32: Float] {
        fades.compactMapValues { $0.alpha < 1 ? 1 - $0.alpha : nil }
    }
}
