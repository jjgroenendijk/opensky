// Which actor the crosshair points at, for Talk. Actors are not in the static collision
// BVH, so this reuses the melee capsule test (`MeleeHitDetector.closestApproach`) with
// the view ray as the segment. The caller handles walls: `updateInteractionTarget(ray:)`
// keeps the talk hit only when it is nearer than the solid hit.
// See docs/skyrim/ui/dialogue-menu.md.

public import OpenSkyFormatsESM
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
nonisolated public struct TalkCandidate: Equatable, Sendable {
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

    /// The capsule's core segment, bottom cap centre to top cap centre — the
    /// same construction `MeleeTarget.segment` makes, so a ray and a swing
    /// agree on where an actor is.
    var segment: (first: SIMD3<Float>, second: SIMD3<Float>) {
        MeleeTarget(key: key, feet: feet, capsule: capsule).segment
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

/// Where a view ray met one actor.
nonisolated public struct TalkHit: Equatable, Sendable {
    public let candidate: TalkCandidate
    /// Travel along the ray at the closest approach, world units. This is the
    /// nearest point on the ray to the capsule's axis rather than the point the
    /// ray entered the capsule at, which is the same simplification
    /// `MeleeHitDetector` makes and is invisible at a crosshair prompt's
    /// resolution.
    public let distance: Float
    /// Midpoint of that closest approach, world space.
    public let position: SIMD3<Float>
}

nonisolated public enum TalkTargetPicker: Sendable {
    /// How far a conversation can start from: the interaction ray's reach. No talk
    /// distance is known from the install, and a second number would let the crosshair
    /// pick an actor the use key then refuses.
    public static let defaultMaximumDistance = InteractionRay.defaultMaximumDistance

    /// False when an actor standing at `feet` with `capsule` is too far from the ray's
    /// origin for `nearest` to pick it. A cheap test before building a candidate.
    public static func mayReach(
        _ feet: SIMD3<Float>,
        along ray: InteractionRay,
        capsule: PlayerCapsule = .standard,
        maximumDistance: Float = defaultMaximumDistance
    ) -> Bool {
        let reach = min(ray.maximumDistance, max(0, maximumDistance))
        return simd_distance(feet, ray.origin) <= reach + capsule.height + capsule.radius
    }

    /// The nearest actor `ray` passes through, or nil when it passes through
    /// none within `maximumDistance`.
    ///
    /// Ties break on the lower reference, for the reason `MeleeHitDetector`
    /// breaks them there: two actors standing in the same doorway must come
    /// back in the same order every frame or the prompt flickers between them.
    public static func nearest(
        ray: InteractionRay,
        candidates: [TalkCandidate],
        maximumDistance: Float = defaultMaximumDistance
    ) -> TalkHit? {
        let reach = min(ray.maximumDistance, max(0, maximumDistance))
        guard reach > 0 else { return nil }
        var best: TalkHit?
        for candidate in candidates {
            guard let hit = touch(ray: ray, reach: reach, candidate: candidate) else {
                continue
            }
            if shouldReplace(best, with: hit) {
                best = hit
            }
        }
        return best
    }

    /// Where one capsule meets the ray, or nil when it does not.
    private static func touch(
        ray: InteractionRay,
        reach: Float,
        candidate: TalkCandidate
    ) -> TalkHit? {
        let upright = TalkBodyPart(
            first: candidate.segment.first, second: candidate.segment.second,
            radius: candidate.capsule.radius
        )
        var best: TalkHit?
        for part in [upright] + candidate.bodyParts {
            guard let hit = touch(ray: ray, reach: reach, part: part, candidate: candidate)
            else { continue }
            if best.map({ hit.distance < $0.distance }) ?? true {
                best = hit
            }
        }
        return best
    }

    private static func touch(
        ray: InteractionRay, reach: Float, part: TalkBodyPart, candidate: TalkCandidate
    ) -> TalkHit? {
        let radius = max(part.radius, 0)
        guard radius > 0 else { return nil }
        let closest = MeleeHitDetector.closestApproach(
            first: (ray.origin, ray.origin + ray.direction * reach),
            second: (part.first, part.second)
        )
        guard simd_distance(closest.onFirst, closest.onSecond) <= radius else {
            return nil
        }
        let travel = simd_dot(closest.onFirst - ray.origin, ray.direction)
        guard travel.isFinite else { return nil }
        return TalkHit(
            candidate: candidate,
            distance: min(max(travel, 0), reach),
            position: (closest.onFirst + closest.onSecond) * 0.5
        )
    }

    private static func shouldReplace(_ current: TalkHit?, with candidate: TalkHit) -> Bool {
        guard let current else { return true }
        if candidate.distance == current.distance {
            return candidate.candidate.reference.rawValue < current.candidate.reference.rawValue
        }
        return candidate.distance < current.distance
    }
}

/// Who the player may use a living actor for, and how: docs/skyrim/crime/pickpocket.md, "Who can be
/// pickpocketed".
nonisolated public struct TalkActivationRule: Equatable, Sendable {
    public var isPlayerSneaking: Bool
    public var isTeammate: Bool
    /// The race's `DATA` flag `0x800000`.
    public var raceAllowsPickpocket: Bool
    /// The race's `DATA` flag `0x200000`, or a script's override.
    public var mayTalk: Bool

    public init(
        isPlayerSneaking: Bool,
        isTeammate: Bool,
        raceAllowsPickpocket: Bool,
        mayTalk: Bool
    ) {
        self.isPlayerSneaking = isPlayerSneaking
        self.isTeammate = isTeammate
        self.raceAllowsPickpocket = raceAllowsPickpocket
        self.mayTalk = mayTalk
    }

    /// A sneaking player's use of this actor opens its pockets.
    public var opensPockets: Bool {
        raceAllowsPickpocket && !isTeammate
    }

    /// Whether the actor shows a prompt at all.
    public var offersPrompt: Bool {
        isPlayerSneaking && !isTeammate ? raceAllowsPickpocket : mayTalk
    }
}
