// Every number the combat mind runs on. No record states an attack cadence, block
// chance, flee threshold or search time, so each value is ours, with its reason
// beside it. A struct, so a test can shorten the durations instead of simulating
// many seconds. The shipping values are `standard`. See docs/skyrim/combat/behavior.md.

import Foundation

/// The cadence, spacing, block, flee and search numbers one combat behavior
/// machine runs on.
nonisolated public struct CombatBehaviorSettings: Equatable, Sendable {
    /// Seconds an actor waits between the end of one attack and the start of the next, when
    /// it has no attack chance; an archer's wait between shots in every case.
    ///
    /// Inherited unchanged from the dev target's `intervalSeconds`, and for its
    /// reason: slow enough that a player can block, draw a bow, and watch what
    /// happened between blows.
    public var attackIntervalSeconds: Float = 1.6

    /// Seconds from an attack starting to its contact step, for an actor whose graph does
    /// not play the swing. Roughly where the vanilla one-handed attack clip puts its `HitFrame`.
    public var windupSeconds: Float = 0.45

    /// Seconds of follow-through after contact, during which no new attack
    /// starts.
    public var recoverySeconds: Float = 0.35

    /// The chance, 0 through 1, that a one-handed swing chains into the next one inside
    /// its follow-through, with no gap. Ours: no record names a combo field.
    public var comboChance: Float = 0.3
    /// The most swings one chain holds: the vanilla one-handed set has three.
    public var maximumComboSwings = 3

    /// How long a stagger holds the attack away.
    public var staggerSeconds: Float = 0.7

    /// The chance, 0 through 1, that an actor guards in the gap before its next
    /// attack. Rolled per cycle from the actor's seeded generator, so fights repeat
    /// and two actors do not block in step. About one gap in three.
    public var blockChance: Float = 0.35

    /// How long a raised guard is held. Equal to `attackIntervalSeconds`, so a block
    /// replaces the wait and does not change the attack cadence. Kept separate so
    /// either can be tuned alone.
    public var blockSeconds: Float = 1.6

    /// How far inside its own weapon reach an actor closes before it stops
    /// approaching, world units.
    ///
    /// A margin rather than zero because the mover's own waypoint tolerance is
    /// twelve units and a target standing exactly at the reach boundary would
    /// otherwise alternate between approaching and spacing every step.
    public var reachSlack: Float = 24

    /// Seconds between movement commands while approaching or fleeing. Each command
    /// paths once; half a second at the eight-actor cap is sixteen queries a second.
    public var commandIntervalSeconds: Float = 0.5

    /// The health fraction, 0 through 1, at or below which an actor breaks off
    /// and runs.
    ///
    /// A fifth of its bar. High enough that a player sees the disengage happen
    /// rather than killing through it, low enough that an actor does not flee
    /// from the first blow it takes.
    public var fleeHealthFraction: Float = 0.2

    /// How far from its current position a fleeing actor asks to be, world
    /// units. About twenty metres in Skyrim's scale.
    public var fleeDistance: Float = 1400

    /// How far from the target a fleeing actor must get before it stops being
    /// in the fight at all, world units.
    ///
    /// Larger than `fleeDistance` would place it in one hop, so a flee that the
    /// navmesh cuts short is retried rather than ending the fight where it
    /// started.
    public var fleeBreakDistance: Float = 1800

    /// The chance, 0 through 1, that an actor within weapon reach casts rather than
    /// swings. Even odds, so a caster neither freezes when closed on nor never casts.
    public var castChance: Float = 0.5

    /// The chance, rolled once per approach, that an actor out of weapon reach casts
    /// rather than closes in. A combat style that prefers weapons lowers it.
    public var rangedCastChance: Float = 1

    /// How long an NPC holds a concentration cast, in seconds. Ours: the player's
    /// trigger sets the duration (<https://en.uesp.net/wiki/Skyrim:Magic_Overview>).
    /// 1.5 s shows the beam and lets the caster re-decide soon.
    public var concentrationSeconds: Float = 1.5

    /// How long an actor that lost its target searches before it gives up: the time
    /// after which the game drops a lost target (docs/skyrim/ai/detection.md).
    public var searchSeconds: Float = 30

    /// Beyond this distance plus its reach an approach runs; inside it slows down.
    public var walkRadius: Float = 0
    /// The band past the back-off radius in which an approach slows to a walk.
    public var slowdownDistance: Float = 0
    /// A caster closer than this backs off before it casts from range. 0 never backs off.
    public var backOffRadius: Float = 0
    /// How the two radii change in a fight, and the timers of the pace. Nil keeps the radii.
    public var advance: CombatAdvanceSettings?
    /// How long a caster may back off before it casts anyway. Ours.
    public var backOffSeconds: Float = 2
    /// A fighter in reach keeps waiting for its next swing until the target is farther
    /// than its striking distance times this.
    public var weaponRangeHoldMult: Float = 1
    /// An actor that chose to close in casts anyway past its striking distance times this.
    public var weaponAbsoluteRangeMult: Float = .infinity
    /// No spell is cast at a target farther than this.
    public var spellRangeCap: Float = .infinity
    /// Below this health fraction an actor casts a healing spell on itself. 0 never heals.
    public var restoreHealthFraction: Float = 0
    /// A shout aims at least this long and releases only within this angle, in radians.
    /// A shout that missed its aim waits the retry time.
    public var shoutAimSeconds: Float = 2
    public var shoutToleranceRadians: Float = 5 * .pi / 180
    public var shoutRetrySeconds: Float = 4
    /// The stage times of a flying actor.
    public var flight = CombatFlightSettings()
    /// The chance, 0 through 1, that an actor in reach starts an attack on one roll. A combat
    /// style sets it from its offensive value. Nil waits `attackIntervalSeconds` instead.
    public var attackChance: Float?
    /// How long an actor in reach waits after a failed attack roll before it rolls again.
    public var attackRollSeconds: Float = 0.25
    /// What the attack chance is multiplied by against a staggered target.
    public var staggeredAttackMult: Float = 1
    /// A combat style sets this: the fighter moves by the movement loop beside its attacks.
    /// Without a style it walks up to its target and holds still between attacks.
    public var movesByStyle = false
    /// The back off, circle, and fall back moves in reach.
    public var closeRange = CombatCloseRangeSettings()
    /// The block loop. A combat style sets it; nil rolls the block chance once per gap.
    public var blockLoop: CombatBlockLoopSettings?
    /// The surround and distant circle moves out of reach, and the strafe of an archer.
    public var movement = CombatMovementSettings(circle: 0.2)
    public var strafe = CombatStrafeSettings(strafe: 0.2)
    /// The flanking loop, for a style with the flanking flag. Nil runs the close loop.
    public var flank: CombatFlankSettings?

    /// The shipping numbers.
    public static let standard = CombatBehaviorSettings()

    /// Every duration divided by ten, for tests that assert on a whole fight
    /// without simulating half a minute of one.
    ///
    /// Probabilities and distances are untouched: shortening a duration changes
    /// how long a test runs, and changing a probability would change what it
    /// tests.
    static let quick = CombatBehaviorSettings(
        attackIntervalSeconds: 0.16,
        windupSeconds: 0.045,
        recoverySeconds: 0.035,
        staggerSeconds: 0.07,
        blockSeconds: 0.16,
        commandIntervalSeconds: 0.05,
        concentrationSeconds: 0.15,
        searchSeconds: 0.8
    )
}

/// How long a flying actor spends in each stage of its fight, and how far it circles.
nonisolated public struct CombatFlightSettings: Equatable, Sendable {
    public var orbitDistance: Float = 4000
    /// The longest ground attack; each is drawn from `groundSecondsMin` up to this.
    public var groundSeconds: Float = 12.5
    public var groundSecondsMin: Float = 8
    public var airSeconds: Float = 5.5
    public var perchSeconds: Float = 4
    /// The chance, 0 to 1, that an air stage ends on a perch.
    public var perchChance: Float = 0.5
    /// The chance, 0 to 1, that an air stage that does not perch ends in a ground attack.
    public var groundChance: Float = 1

    public init() {}
}
