// The vocabulary of a combat behavior machine: the actor's phase in a fight,
// what it was told this step, and what it asks for. One phase enum, because the
// states exclude each other, so an illegal mix cannot be written.
// See docs/skyrim/combat/behavior.md.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface
public import OpenSkyPerceptionInterface
import simd

/// What one observer makes of its target, as the combat layer needs it: a
/// projection of `DetectionPairState`, not the raw detection level.
nonisolated public struct CombatAwareness: Equatable, Sendable {
    /// How aware the observer is.
    public var state: DetectionState
    /// Where the target was when it was last perceived, or nil when nothing has
    /// been perceived or everything perceived has decayed away. This is what a
    /// searching actor walks to.
    public var lastKnownPosition: SIMD3<Float>?

    /// Nothing perceived.
    public static let unaware = CombatAwareness(state: .unaware, lastKnownPosition: nil)

    /// Perceived outright, at `position`.
    public static func detected(at position: SIMD3<Float>) -> CombatAwareness {
        CombatAwareness(state: .detected, lastKnownPosition: position)
    }

    /// Whether the observer has the target right now.
    var isDetected: Bool {
        state == .detected
    }

    public init(state: DetectionState, lastKnownPosition: SIMD3<Float>? = nil) {
        self.state = state
        self.lastKnownPosition = lastKnownPosition
    }
}

/// One spell an actor could cast this step. Resolved by the session, so the
/// decision layer and the cast loop agree on cost.
nonisolated public struct CombatSpellOption: Equatable, Sendable {
    /// The SPEL this option casts.
    public let spell: ReferenceKey
    /// Magicka one cast takes, from `ResolvedSpell.cost`.
    public let cost: Float
    /// How far it reaches, world units, already resolved: SPIT's range, or the
    /// session's own aimed ceiling for a record that bounds nothing.
    public let range: Float
    /// SPIT's charge time, which is how long the actor holds the cast before it
    /// leaves the hand.
    public let chargeSeconds: Float
    /// True for a concentration spell, which is maintained rather than
    /// released the instant it finishes charging.
    public let isConcentration: Bool
    /// What the cast is for: an attack, a heal on the caster, or a shout.
    public var purpose: CombatSpellPurpose
    /// For a shout, the word's recovery time before the actor shouts again.
    public let cooldownSeconds: Float
    /// For a spell with a Script effect, the seconds its caster then waits before any such
    /// spell again: the largest `MGEF` script AI delay. Nil for every other spell.
    public var scriptDelay: Float?
    /// The game's rating of the spell, with the ranged bonus (`NPCSpellRating`).
    public var score: Float = 0
    /// The sum of the spell's effect magnitudes, for the combat strength.
    public var magnitudeSum: Float = 0

    public init(
        spell: ReferenceKey,
        cost: Float,
        range: Float,
        chargeSeconds: Float = 0,
        isConcentration: Bool = false,
        purpose: CombatSpellPurpose = .attack,
        cooldownSeconds: Float = 0
    ) {
        self.spell = spell
        self.cost = cost
        self.range = range
        self.chargeSeconds = chargeSeconds
        self.isConcentration = isConcentration
        self.purpose = purpose
        self.cooldownSeconds = cooldownSeconds
    }
}

nonisolated public enum CombatSpellPurpose: String, Equatable, Sendable {
    case attack
    /// A healing spell the actor casts on itself.
    case heal
    /// A shout: aimed by facing the target, released without a hand.
    case shout
}

/// What one actor can pay for and what it could cast.
nonisolated public struct CombatCastingProfile: Equatable, Sendable {
    /// Magicka available right now, which is what affordability is checked
    /// against.
    public var magicka: Float = 0
    /// The hostile spells the actor knows that this build can actually deliver,
    /// in ascending spell order.
    public var options: [CombatSpellOption] = []
    /// Healing spells the actor can cast on itself, in ascending spell order.
    public var heals: [CombatSpellOption] = []
    /// The shouts the actor knows, in ascending spell order.
    public var shouts: [CombatSpellOption] = []

    /// An actor that knows nothing castable — every actor before 19.10, and
    /// every warrior after it.
    public static let none = CombatCastingProfile()

    public init(
        magicka: Float = 0, options: [CombatSpellOption] = [],
        heals: [CombatSpellOption] = [], shouts: [CombatSpellOption] = []
    ) {
        self.magicka = magicka
        self.options = options
        self.heals = heals
        self.shouts = shouts
    }
}

/// Everything one machine is told about the world for one fixed step.
///
/// A flat value rather than a world handle, for the reason
/// `CombatActorObservation` is one: the machine cannot then reach past what it
/// was given, and a test hands it a literal.
nonisolated struct CombatBehaviorInputs: Equatable, Sendable {
    /// Where the acting actor is standing, world space.
    var actorPosition: SIMD3<Float>
    /// Where its target is standing, world space.
    var targetPosition: SIMD3<Float>
    /// What the actor currently makes of that target.
    var awareness: CombatAwareness
    /// The actor's own weapon reach, world units, already scaled.
    var reach: Float
    /// Current health over maximum, 0 through 1.
    var healthFraction: Float
    /// False once the target is dead, which ends the fight whatever else is
    /// true.
    var isTargetAlive: Bool
    /// True when a script called `StartCombat`, which engages the actor without
    /// waiting for it to perceive anything and keeps it engaged while it cannot.
    var isForced: Bool
    /// False for a ridden mount the start-combat gate refuses: it starts no fight.
    var mayStartCombat = true
    /// The actor flees where another would start the fight: Aggression 0 and Confidence 0,
    /// at an aggro radius attack or with the race flag.
    var fleesAtOnce = false
    /// What the actor could cast and what it can pay for.
    var casting: CombatCastingProfile
    /// What running magic effects force on the actor, such as fear.
    var influence: ActorMagicInfluence
    /// The actor's Confidence beside its target. Nil keeps the health-fraction rule.
    var temperament: CombatTemperament?
    /// Radians between where the actor faces and the target, for aiming a shout.
    var facingError: Float = 0
    /// The actor's race flies (`RACE` flag 0x80).
    var flies = false
    /// The actor swings a one-handed weapon, whose attacks can chain.
    var canChain = false
    /// The archer's distances and shot rules, nil for an actor without a bow.
    var archery: NPCArcheryRange?
    /// False while a charged attack spell waits for its aim or for a free line of fire.
    var castMayLeave = true
    /// False while the weapon is still being drawn, or the graph is in no state an attack
    /// starts from; no attack or cast starts then.
    var weaponOut = true
    /// The target is staggered, which changes the attack chance.
    var targetIsStaggered = false
    /// The actor's own radius, scaled, which sets the least circle arc and fallback.
    var actorRadius: Float = 0
    /// How far the actor's attack clips carry it up to their hits, at least 0.
    var attackTravel: Float = 0
    /// The actor's and the target's bound radii together, which the range gate adds.
    var bodyRadii: Float = 0
    /// The target's yaw, or nil when unknown; its velocity, from its track.
    var targetYaw: Float?
    var targetVelocity = SIMD3<Float>.zero
    /// The fighter's own velocity, from its track, and its walk and run speeds, or nil when
    /// they do not matter.
    var actorVelocity = SIMD3<Float>.zero
    var walkRunSpeeds: CombatWalkRunSpeeds?
    /// The fighters on the same target, this one included.
    var groupSize = 1
    /// The target is the player, against whom the circle angle is smaller.
    var targetIsPlayer = false
    /// What the target does, which the block loop reads.
    var target = CombatTargetActions()
    /// The item in the hand can block; it can bash, and the attack list has a bash.
    var canBlock = false
    var canBash = false
    /// The places round its target, and the fighter's own.
    var place = CombatPlaceInputs()
    /// The ranges it moves by. Nil works them out from `reach`.
    var moveDistances: CombatMoveDistances?
    var moves = CombatMoveInputs()
    /// A one-handed melee weapon in each hand, so each hand rolls its own attack chance.
    var holdsTwoWeapons = false
    /// The race lists its left hand slot before its right one, so that hand rolls first.
    var leftHandFirst = false
    /// The point the actor's walk heads for now. Nil once the walk has ended.
    var pathPoint: SIMD3<Float>?
    /// Set while no path reaches the target: a weapon or spell must reach past it.
    var unreachableDistance: Float?

    init(
        actorPosition: SIMD3<Float>,
        targetPosition: SIMD3<Float>,
        awareness: CombatAwareness = .unaware,
        reach: Float = 0,
        healthFraction: Float = 1,
        isTargetAlive: Bool = true,
        isForced: Bool = false,
        casting: CombatCastingProfile = .none,
        influence: ActorMagicInfluence = .none,
        temperament: CombatTemperament? = nil
    ) {
        self.actorPosition = actorPosition
        self.targetPosition = targetPosition
        self.awareness = awareness
        self.reach = reach
        self.healthFraction = healthFraction
        self.isTargetAlive = isTargetAlive
        self.isForced = isForced
        self.casting = casting
        self.influence = influence
        self.temperament = temperament
    }

    /// Ground-plane distance between the actor and its target.
    ///
    /// Planar rather than solid, because reach is compared against it and an
    /// actor standing on a table is not out of sword range for being two
    /// metres up.
    var distance: Float {
        let offset = targetPosition - actorPosition
        return simd_length(SIMD2(offset.x, offset.y))
    }

    /// The distance to where the target will be in half a second.
    var distanceAhead: Float {
        let offset = targetPosition + targetVelocity * 0.5 - actorPosition
        return simd_length(SIMD2(offset.x, offset.y))
    }

    var distances: CombatMoveDistances {
        moveDistances ?? .melee(weaponReach: reach, radii: bodyRadii)
    }

    /// Both bodies' radii, which the game adds to its close-range distances.
    var fighterRadii: Float {
        actorRadius + target.radius
    }
}

/// Where the machine wants the actor to be, handed to 16.4 movement.
///
/// Positions rather than directions, because the NPC mover takes a point
/// and paths to it: a direction would need a second authority to turn it into
/// somewhere the navmesh actually reaches.
nonisolated enum CombatMovementCommand: Equatable, Sendable {
    /// Close on the target.
    case approach(SIMD3<Float>)
    /// Go and look at the last place the target was perceived.
    case investigate(SIMD3<Float>)
    /// Get away from the target.
    case flee(SIMD3<Float>)
    /// Walk to a point near the target: a back off, circle, or fallback.
    case reposition(SIMD3<Float>)
    /// Stop where you are.
    case hold

    /// The point this command paths to, or nil for `hold`.
    var destination: SIMD3<Float>? {
        switch self {
        case let .approach(point), let .investigate(point), let .flee(point),
             let .reposition(point): point
        case .hold: nil
        }
    }
}

/// What one advanced step of one machine did.
nonisolated struct CombatBehaviorStep: Equatable, Sendable {
    /// The phase after the step.
    var phase = CombatBehaviorPhase.idle
    /// True on the step the fight began, which is the step combat entry is
    /// recorded on.
    var startedFight = false
    /// True on the step an attack began, which is the step the attack clip is
    /// asked for.
    var startedAttack = false
    /// True on the step a bash began, with `startedAttack`.
    var startedBash = false
    /// True on the contact step, which is the step the hit volume runs on.
    var reachedContact = false
    /// True on the step a guard went up.
    var raisedBlock = false
    /// True on the step a search began.
    var startedSearch = false
    /// The spell whose cast began this step, or nil when none did. Carries the
    /// option rather than a flag so the runtime casts what the machine chose
    /// rather than re-choosing for itself.
    var startedCast: CombatSpellOption?
    /// The spell whose cast the machine let go of this step, which is the step
    /// the magicka is spent and the delivery happens on.
    var releasedCast: CombatSpellOption?
    /// True on the step a cast in flight was dropped without being released —
    /// the actor broke off, lost its target or gave up mid-charge.
    var cancelledCast = false
    /// True on the step pursuit ended, which is the step the 16.5 package is
    /// resumed on.
    var endedPursuit = false
    /// Where the actor should be heading, or nil when this step asked for no
    /// change in movement.
    var command: CombatMovementCommand?
    /// The pace of the command's approach; nil lets the mover pick its gait.
    var pace: CombatPace?
    /// What the movement loop of a styled fighter does. Nil for any other actor, which
    /// follows `command`.
    var move: CombatMoveStep?
    /// The hand whose roll started the attack, for an actor that rolls per hand.
    var attackHand: MeleeStrikeHand?
}
