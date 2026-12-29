// Live projectiles: what is in the air, how it advances, what it hits, and what
// stays behind. Each frame is one flight update. Impacts resolve in
// projectile-id order. World access goes through `ProjectileWorld`.
// See docs/skyrim/combat/projectiles.md.

import Foundation
public import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

@MainActor
public final class ProjectileRuntime {
    /// How many finished shots the trace keeps. A handful, because the readout
    /// shows the newest and a reader is looking at the last thing they did.
    public static let traceLimit = 16
    /// How many arrows may stay stuck in the world at once; the oldest despawns.
    static let stuckLimit = CombatTransientLimits.standard.stuckProjectiles
    /// The longest update, so a stall does not throw a shot across the cell. The same
    /// bound `PhysicsStep.maximumFrameTime` puts on the capsule.
    public static let maximumFrameTime = PhysicsStep.maximumFrameTime

    public let settings: ArcherySettings
    /// How an EFIT area becomes a radius in world units. Settable, because the
    /// conversion is uncertain; see `MagicAreaSettings`.
    var areaSettings = MagicAreaSettings.documentedDefaults
    /// Stick depth, time in an actor, and recovery; the coordinator sets them.
    public var arrows = ArrowSettings.vanilla
    /// The cone look-ahead distance and timer; the coordinator sets them.
    var magicWorld = MagicWorldSettings.vanilla
    var hanging = HungProjectiles()
    /// The seeded generator an NPC spell's aim noise draws from.
    var spellAimRandom = ConditionRandom()
    /// Bounced arrows that wait for their body.
    var thrown: [ReferenceKey] = []
    /// Projectiles in the air, in id order.
    public internal(set) var live: [LiveProjectile] = []
    /// Runes a cone or a spell touched; each goes off on its own next update, and stays
    /// here until it leaves `live`, so it is hit only once.
    var triggeredRunes: Set<Int> = []
    /// The most recent finished shots, oldest first.
    public private(set) var trace: [ProjectileTrace] = []
    /// Arrows that stuck in the world or bounced, oldest first, with the key each was
    /// spawned under.
    public internal(set) var stuck: [(arrow: StuckProjectile, key: ReferenceKey?)] = []
    /// Some stuck arrow is drawn away from where it stuck.
    var posesArrows = false
    /// The models that hang on actors, and spell missiles stuck in the world, oldest first.
    public internal(set) var hung: [HungProjectile] = []
    public internal(set) var firedCount = 0
    /// The auto-aim target of the player's last shot, or nil when it had none.
    public internal(set) var lastAutoAim: ProjectileAimCandidate?
    private(set) var impactCount = 0

    /// Resolves the IPCT chain for a landed arrow. Nil in a synthetic session,
    /// and then impacts are silent rather than absent.
    public var impacts: MeleeImpactResolver?
    /// Detonates a PROJ explosion link. Nil in a synthetic session, and then nothing explodes.
    var explosions: ExplosionRuntime? {
        didSet { explosions?.projectiles = self }
    }

    /// The newest launch of each flame that is still held, with the seconds since.
    var flames: [(flame: LiveProjectile, age: Float)] = []
    /// Blasts since the last update, which may break a destructible projectile.
    var pendingBlasts: [ProjectileBlast] = []

    /// `private(set)` rather than `private` so the satellite files can read it.
    /// Weak, because the world owns this runtime.
    public private(set) weak var world: (any ProjectileWorld)?
    var nextID = 1

    init(settings: ArcherySettings, world: (any ProjectileWorld)? = nil) {
        self.settings = settings
        self.world = world
    }

    // MARK: - Firing

    /// Launches one projectile and consumes what it was fired from. The inventory
    /// removal comes first: an empty quiver fires nothing. A spell already paid in
    /// `CasterRuntime`.
    /// - Returns: the projectile, or nil when the shot could not be taken.
    @discardableResult
    public func fire(_ shot: ProjectileShot) -> LiveProjectile? {
        guard let world else { return nil }
        let shooter = world.projectileShooter
        let hand = shot.payload.arrow == nil ? nil : world.arrowLaunchPoint(isBolt: shot.isBolt)
        return fire(shot, from: hand.map(shooter.launching(from:)) ?? shooter)
    }

    /// Launches one projectile from a shooter other than the camera holder, such as
    /// an NPC's spell. The flight, impact query, and bounds are the same.
    @discardableResult
    public func fire(_ shot: ProjectileShot, from shooter: ProjectileShooter) -> LiveProjectile? {
        Firing(owner: self).fire(shot, from: shooter)
    }

    // MARK: - Simulation

    /// Advances every live projectile by `frameTime`, in one update.
    ///
    /// - Returns: the traces of every projectile that ended this frame.
    @discardableResult
    public func advance(by frameTime: Float) -> [ProjectileTrace] {
        evictUnloadedStuckArrows()
        ProjectileLandings(owner: self).launchThrownArrows()
        ProjectileLandings(owner: self).followHosts()
        ProjectileLandings(owner: self).ageHungProjectiles(by: frameTime)
        ageFlames(by: frameTime)
        let broken = applyPendingBlasts()
        let step = min(max(frameTime.isFinite ? frameTime : 0, 0), Self.maximumFrameTime)
        guard !live.isEmpty, step > 0 else { return broken }
        return broken + stepAll(dt: step)
    }

    /// Removes every live projectile without resolving it, and every model that hangs on
    /// an actor. Called when the bridge resets, so a teleport does not
    /// carry an arrow through a door and land it in the wrong cell — and on a
    /// world-state reload, which is what makes an in-flight projectile a thing
    /// that does not survive a save/load.
    func despawnAll() {
        for projectile in live {
            record(projectile, outcome: .cancelled, at: projectile.position, impact: nil)
        }
        live = []
        flames = []
        hung = []
    }

    /// Pulls every stuck arrow back out of the world, as a full reset does.
    func clearStuckArrows() {
        removeStuckArrows(Array(stuck.indices))
    }

    /// Replaces the placed runes of `cell` with `runes`, for
    /// `ProjectileRuntimePlacedRunes.swift`, which builds them.
    func replacePlacedRunes(
        in cell: CellSceneLocation,
        with runes: (inout Int) -> [LiveProjectile]
    ) {
        live.removeAll { $0.isPlaced && $0.location == cell }
        live += runes(&nextID)
    }

    /// Drops the first `count` live projectiles without recording anything.
    /// Internal for `ProjectileRuntimeBounds.swift`, which records them itself
    /// before calling this; `live` stays `private(set)` so nothing else can.
    func removeOldestLive(_ count: Int) {
        var left = max(0, count)
        live.removeAll { projectile in
            guard left > 0, !projectile.isPlaced else { return false }
            left -= 1
            return true
        }
    }

    // MARK: - Private

    /// One update of every live projectile.
    private func stepAll(dt: Float) -> [ProjectileTrace] {
        var survivors: [LiveProjectile] = []
        survivors.reserveCapacity(live.count)
        var finished: [ProjectileTrace] = []
        for var projectile in live {
            let previous = projectile.state.position
            if projectile.isPlaced || projectile.waitsForItsStart {
                projectile.state.age += dt
            } else {
                projectile.state = ProjectileFlight.step(
                    projectile.state, profile: projectile.profile, dt: dt
                )
            }
            projectile.hasStarted = true
            if projectile.profile.isCone {
                ProjectileAreaHits(owner: self).lookDown(&projectile, dt: dt)
                ProjectileAreaHits(owner: self).damageFirstObject(of: &projectile)
                ProjectileAreaHits(owner: self).coneObjects(of: &projectile, from: previous)
                let hits = ProjectileAreaHits(owner: self).coneHits(of: &projectile, from: previous)
                for hit in hits {
                    finished.append(resolve(projectile, impact: hit))
                    projectile.hasSentHitEvent = true
                }
            } else if !projectile.isPlaced, projectile.payload.spell != nil {
                ProjectileAreaHits(owner: self).triggerRunes(by: projectile, sphere: ConeSphere(
                    from: previous, to: projectile.position,
                    radius: projectile.profile.collisionRadius
                ))
            }
            if
                !projectile.profile.isCone, !projectile.isPlaced,
                let impact = impact(of: projectile, from: previous)
            {
                finished.append(resolve(projectile, impact: impact))
                continue
            }
            if let detonation = ProjectileAreaHits(owner: self).alternateDetonation(
                of: &projectile,
                dt: dt
            ) {
                finished.append(resolve(projectile, impact: detonation, detonated: true))
                continue
            }
            if let outcome = ProjectileLandings(owner: self).expiry(of: projectile) {
                finished.append(
                    record(projectile, outcome: outcome, at: projectile.position, impact: nil)
                )
                continue
            }
            survivors.append(projectile)
        }
        live = survivors
        triggeredRunes.formIntersection(live.map(\.id))
        return finished
    }

    /// What this step's travelled segment touched, or nil.
    private func impact(
        of projectile: LiveProjectile,
        from previous: SIMD3<Float>
    ) -> ProjectileImpact? {
        Firing(owner: self).impact(of: projectile, from: previous)
    }

    /// Damage or effects, impact sound and stick for one landed projectile.
    private func resolve(
        _ projectile: LiveProjectile,
        impact: ProjectileImpact,
        detonated: Bool = false
    ) -> ProjectileTrace {
        impactCount += 1
        let landings = ProjectileLandings(owner: self)
        let impact = landings.onBody(impact, of: projectile)
        let landing = ProjectilePayloadLanding(
            world: world, areaSettings: areaSettings, impacts: impacts, explosions: explosions
        ).land(projectile, impact: impact)
        let ending = detonated ? .vanishes : ProjectileEnding.of(landing.contact, arrows: arrows)
        let didBounce = ending == .bounces && landings.bounce(projectile, off: impact)
        let didStick = ending == .sticks && landings.stick(projectile, at: impact)
        var trace = record(
            projectile,
            outcome: detonated ? .detonated : (impact.isActor ? .hitActor : .hitStatic),
            at: impact.position,
            impact: impact,
            appliedDamage: landing.appliedDamage,
            stuck: didStick,
            spellHit: landing.spellHit
        )
        trace.bounced = didBounce
        trace.blow = landing.blow
        self.trace[self.trace.count - 1] = trace
        return trace
    }

    /// Files one finished projectile in the trace.
    /// Internal for the same reason `removeStuckArrows(_:)` is.
    @discardableResult
    public func record(
        _ projectile: LiveProjectile,
        outcome: ProjectileOutcome,
        at position: SIMD3<Float>,
        impact: ProjectileImpact?,
        appliedDamage: Float = 0,
        stuck: Bool = false,
        spellHit: SpellHitReport? = nil
    ) -> ProjectileTrace {
        let aimed = projectile.launchPosition
            + projectile.launchDirection * projectile.state.travelled
        var entry = ProjectileTrace(
            endPosition: position,
            flightTime: projectile.state.age,
            travelled: projectile.state.travelled,
            drop: max(0, aimed.z - position.z),
            outcome: outcome,
            target: impact?.target,
            appliedDamage: appliedDamage,
            material: impact?.material,
            stuck: stuck,
            spellHit: spellHit,
            // Only a landed hit provokes: a projectile that expired in the air
            // never reached anybody to make angry.
            provokes: outcome.isImpact && projectile.payload.provokes
        )
        entry.shooter = projectile.shooter
        entry.arrow = projectile.payload.arrow
        trace.append(entry)
        if trace.count > Self.traceLimit {
            trace.removeFirst(trace.count - Self.traceLimit)
        }
        return entry
    }
}

/// What a landed or deflected projectile does next: it sticks, bounces, or ends.
struct ProjectileLandings {
    let owner: ProjectileRuntime
}

/// The projectiles that hit an area: cones that grow as they fly, and explosions set off
/// in the air.
struct ProjectileAreaHits {
    let owner: ProjectileRuntime
}
