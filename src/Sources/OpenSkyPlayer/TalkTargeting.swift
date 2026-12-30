// Which actors the crosshair may pick, for Talk. Actors are not in the static collision
// trees, so each candidate brings its own shapes for the two tests of `ActivationPick`.
// See docs/opensky/world/interaction.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

/// The handler slots of a Talk activation. The enum order is the delivery order.
public enum TalkActivationStep: Int, FramePhase {
    case dialogue
    /// A test or a readout records the activation after the menu opened.
    case log
}

/// The streamer's Talk seam: the candidates, the current pick, and where an activation
/// goes. One value, because the three parts belong together.
@MainActor
public struct TalkTargetingSeam {
    /// The resident actors the view ray may pick up, given that ray so it can skip the
    /// rest. A seam, because who is worth talking to depends on death, hostility, and
    /// world state the app owns, not on streaming. Nil in a session that never wired it.
    public var candidateSource: ((InteractionRay) -> [TalkCandidate])?
    /// What a script's use of one resident actor is, without the shapes a ray needs.
    public var candidate: ((ReferenceKey) -> TalkCandidate?)?
    /// Fires when the use key activates a Talk target, in `TalkActivationStep` order.
    public let activations = FrameSchedule<TalkActivationStep, TalkActivationEvent>()
    /// The actor the current interaction target names, retained from the pick
    /// so activation does not have to resolve it again.
    public var speaker: ReferenceKey?

    public init() {}
}

/// One actor the crosshair may pick up, in the shape targeting needs and no
/// other. Deliberately not `CombatActorObservation`: that type carries a
/// facing, a scale and a death latch because a swing needs them, and it carries
/// no `FormID`, which a `PlacedInteraction` does. The app builds these from the
/// same resident-actor walk that builds those.
nonisolated public struct TalkCandidate: Sendable {
    /// Session-stable identity, which is what a dialogue-entry event carries
    /// and what said-state and the speaker's runtime state are filed under.
    public let key: ReferenceKey
    /// The placed ACHR, so the picked actor can ride in a `PlacedInteraction`
    /// beside every other crosshair target.
    public let reference: FormID
    /// Its NPC_ record.
    public let base: FormID
    /// Capsule bottom, world space, in the same convention `MeleeTarget` uses.
    public let feet: SIMD3<Float>
    /// Capsule dimensions. Actors share the player's, as they do in melee:
    /// nothing in this engine resolves a per-race capsule yet.
    public let capsule: PlayerCapsule
    /// FULL name when one resolves, else something that still names the actor.
    /// Never empty, so the crosshair prompt always reads as a sentence.
    public let name: String
    /// The prompt's verb, such as `sRide` on a mount. Nil reads "Talk to".
    public let actionLabel: String?
    /// A sneaking player's use opens the pockets instead of a talk.
    public var opensPockets = false
    /// A dead actor, which the crosshair offers to search instead.
    public var isDead = false
    /// What a long body, such as a horse's, fills beside the upright capsule, so the
    /// crosshair finds it anywhere along its length.
    public var bodyParts: [TalkBodyPart] = []
    /// The posed hit bodies of its skeleton, such as a horse's head and legs.
    public var hitBodies: [StaticCollisionShape] = []
    /// Its drawn meshes at their present pose, for the thin ray; nil when none are known.
    public var drawnShapes: [DrawnPickShape]?
    /// It sits, sleeps, or is dead, so its controller body is no longer where it stands.
    public var isOffItsController = false
    /// An extra large race, which may be used from farther away.
    public var isExtraLarge = false
    /// The pick stops at it, but the HUD shows no words, and the use only sends
    /// `OnActivate`.
    public var hidesPrompt = false
    /// It fights the player, so the crosshair stops at it without words.
    public var fightsPlayer = false
    /// The whole text of a commanded actor, such as "Lydia's Familiar".
    public var fixedPrompt: String?
    /// Its furniture disables activation: the pick stops at it, and it is no target.
    public var isRefused = false

    public init(
        key: ReferenceKey,
        reference: FormID,
        base: FormID,
        feet: SIMD3<Float>,
        capsule: PlayerCapsule = .standard,
        name: String,
        actionLabel: String? = nil
    ) {
        self.actionLabel = actionLabel
        self.key = key
        self.reference = reference
        self.base = base
        self.feet = feet
        self.capsule = capsule
        self.name = name
    }

    /// Where the thin ray meets the actor: its drawn model, or its bodies without one.
    public func exactHit(along ray: InteractionRay) -> InteractionRayHit? {
        guard let drawnShapes else {
            return InteractionRaycaster.nearestHit(ray: ray, shapes: exactShapes)
        }
        return drawnShapes.compactMap { shape -> InteractionRayHit? in
            switch shape {
            case let .sphere(sphere):
                sphere.pickDistance(from: ray.origin, along: ray.direction).map {
                    InteractionRayHit(reference: reference, position: sphere.center, distance: $0)
                }
            case let .triangles(vertices, indices, transform):
                InteractionRaycaster.hit(ray: ray, shape: StaticCollisionShape(
                    reference: reference, transform: transform,
                    geometry: .triangleSoup(vertices: vertices, indices: indices),
                    bounds: ray.bounds
                ))
            }
        }.min { $0.distance < $1.distance }
    }

    /// The bodies a sight ray meets: the hit bodies, or the controller of an actor without any.
    public var exactShapes: [StaticCollisionShape] {
        hitBodies.isEmpty ? controllerShapes : hitBodies
    }

    /// What the moving sphere may touch.
    public var touchShapes: [StaticCollisionShape] {
        isOffItsController && !hitBodies.isEmpty ? hitBodies : controllerShapes + hitBodies
    }

    /// The upright capsule and the parts of a long body.
    private var controllerShapes: [StaticCollisionShape] {
        let segment = MeleeTarget(key: key, feet: feet, capsule: capsule).segment
        let upright = TalkBodyPart(
            first: segment.first, second: segment.second, radius: capsule.radius
        )
        return ([upright] + bodyParts).filter { $0.radius > 0 }.map { $0.shape(of: reference) }
    }
}

/// One capsule of an actor's body: a segment and a radius. Equal ends make a ball.
nonisolated public struct TalkBodyPart: Equatable, Sendable {
    public let first: SIMD3<Float>
    public let second: SIMD3<Float>
    public let radius: Float

    public init(first: SIMD3<Float>, second: SIMD3<Float>, radius: Float) {
        self.first = first
        self.second = second
        self.radius = radius
    }

    func shape(of reference: FormID) -> StaticCollisionShape {
        let extent = SIMD3(repeating: radius)
        return StaticCollisionShape(
            reference: reference,
            transform: matrix_identity_float4x4,
            geometry: .capsule(first: first, second: second, radius: radius),
            bounds: ModelBounds(
                min: simd_min(first, second) - extent, max: simd_max(first, second) + extent
            )
        )
    }

    /// A long body's capsule along its length and its two end balls, placed at `feet`
    /// and turned to `yaw`, counter-clockwise from +X. See docs/skyrim/physics/character-shapes.md.
    public static func parts(
        of shape: LongBodyShape, feet: SIMD3<Float>, yaw: Float
    ) -> [TalkBodyPart] {
        let balls = shape.bodyBallFeet(at: feet, yaw: yaw)
        let lift = SIMD3<Float>(0, 0, shape.bodyRadius)
        var parts: [TalkBodyPart] = []
        if let head = balls.first, let tail = balls.last {
            parts.append(TalkBodyPart(
                first: head + lift, second: tail + lift, radius: shape.bodyRadius
            ))
        }
        let endLift = SIMD3<Float>(0, 0, shape.endRadius)
        for end in shape.endFeet(at: feet, yaw: yaw, lift: 0) {
            parts.append(TalkBodyPart(
                first: end + endLift, second: end + endLift, radius: shape.endRadius
            ))
        }
        return parts
    }
}

nonisolated public enum TalkTargetPicker: Sendable {
    /// False when an actor standing at `feet` is too far from the ray's origin for the
    /// crosshair to reach any part of it. `size` is the longest half diagonal of a long
    /// body, or zero. A cheap test before building a candidate.
    public static func mayReach(
        _ feet: SIMD3<Float>, along ray: InteractionRay, size: Float = 0
    ) -> Bool {
        let capsule = PlayerCapsule.standard
        let body = max(capsule.height + capsule.radius, 2 * size)
        return simd_distance(feet, ray.origin) <= ray.maximumDistance + body
    }
}

/// Who the player may use a living actor for, and how: docs/skyrim/crime/pickpocket.md, "Who can be
/// pickpocketed".
nonisolated public struct TalkActivationRule: Equatable, Sendable {
    public var isPlayerSneaking: Bool
    /// A teammate, or an actor the player commands. Sneaking changes nothing for it.
    public var followsPlayer: Bool
    /// The race's `DATA` flag `0x800000`.
    public var raceAllowsPickpocket: Bool
    /// The race's `DATA` flag `0x200000`, or a script's override.
    public var mayTalk: Bool

    public init(
        isPlayerSneaking: Bool,
        followsPlayer: Bool,
        raceAllowsPickpocket: Bool,
        mayTalk: Bool
    ) {
        self.isPlayerSneaking = isPlayerSneaking
        self.followsPlayer = followsPlayer
        self.raceAllowsPickpocket = raceAllowsPickpocket
        self.mayTalk = mayTalk
    }

    /// A sneaking player's use of this actor opens its pockets.
    public var opensPockets: Bool {
        raceAllowsPickpocket && !followsPlayer
    }

    /// Whether the actor shows a prompt at all.
    public var offersPrompt: Bool {
        isPlayerSneaking && !followsPlayer ? opensPockets : mayTalk
    }
}
