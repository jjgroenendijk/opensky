// Each frame: splashes where actors and loose bodies enter water, damage where a fast
// heavy body strikes an actor, and knockdowns in fast water. Keeps the last pushes for
// the readout. The rules are in `ImpulseRules` and `WaterImpacts`
// (docs/skyrim/physics/impulses.md).

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyPhysics
import simd

/// The loose bodies a push can reach, and the solver that moves them.
@MainActor
public protocol ImpulseBodyWorld: AnyObject {
    func impulseBodies() -> [ImpulseBody]
    func applyBodyImpulse(_ impulse: BodyImpulse)
}

/// What the frame step reads and changes.
@MainActor
public protocol ImpulseWorld: ImpulseBodyWorld {
    func impulseActors() -> [MeleeTarget]
    /// The water surface height here, or nil where there is none.
    func waterHeight(at position: SIMD2<Float>) -> Float?
    /// The water current at a point under a surface, game units per second.
    func waterCurrent(at point: SIMD3<Float>) -> SIMD3<Float>?
    /// Water of a `WATR` with flag 0x1, where nothing splashes.
    func isDangerousWater(at point: SIMD3<Float>) -> Bool
    /// RACE size: 0 small, 1 normal, 2 large, 3 very large.
    func raceSize(of actor: ReferenceKey) -> Int
    /// False for an actor whose race is "Not Pushable": a hit does not knock it back.
    func isPushable(_ actor: ReferenceKey) -> Bool
    /// Pushes an actor along the ground. False when it cannot be pushed.
    @discardableResult
    func knockActor(_ actor: ReferenceKey, velocity: SIMD3<Float>, knockdown: Bool) -> Bool
    /// Knocks an actor down, away from `source`, with `magnitude` in Havok metres a second.
    @discardableResult
    func knockDown(_ actor: ReferenceKey, from source: SIMD3<Float>, magnitude: Float) -> Bool
    /// The same, for a target that may stagger instead: `staggerMult` is the incoming
    /// stagger perk entries' factor.
    @discardableResult
    func knockDown(
        _ actor: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult: Float
    ) -> Bool
    func actorHealth(of actor: ReferenceKey) -> (current: Float, maximum: Float)?
    @discardableResult
    func applyPhysicsDamage(_ amount: Float, to actor: ReferenceKey) -> Bool
    func showSplash(_ splash: SplashEvent)
    /// What the fall-in splash needs of a living actor's body; nil leaves it out.
    func actorSplashBody(of actor: ReferenceKey) -> ActorSplashBody?
    func showActorSplash(_ splash: ActorSplash)
    /// Starts a ring on the water at `position`; `strength` runs 0 to 1.
    func showWaterRipple(at position: SIMD3<Float>, strength: Float)
    /// The actors and bodies that stand in water this frame, at the surface.
    func waterContacts(_ contacts: [WaterSample])
    /// Plays the sound of a loose body hitting something.
    func playCollision(_ collision: BodyCollision)
    /// Deals destruction damage from a body's impact. False when `object` is not destructible.
    func applyPhysicsDestruction(_ amount: Float, to object: ReferenceKey) -> Bool
}

extension ImpulseWorld {
    @discardableResult
    public func knockDown(
        _ actor: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult _: Float
    ) -> Bool {
        knockDown(actor, from: source, magnitude: magnitude)
    }

    public func waterContacts(_: [WaterSample]) {}
    public func playCollision(_: BodyCollision) {}
}

@MainActor
public final class ImpulseRuntime {
    public static let eventLimit = 12

    public weak var world: (any ImpulseWorld)?
    public var settings: ImpulseSettings
    public var water: WaterImpactSettings
    public private(set) var events: [ImpulseEvent] = []
    public private(set) var splashCount = 0
    private var splashes = SplashTracker()
    private var actorSplashes = ActorSplashTracker()
    /// Body and actor pairs in contact, so one strike hurts once.
    private var touching: Set<[ReferenceKey]> = []
    /// Actors that fast water knocked down and that have not left it yet.
    private var inFastWater: Set<ReferenceKey> = []
    private var collisions = BodyCollisionTracker()
    /// Bodies the player threw with telekinesis that have hit nothing yet.
    private var thrownByPlayer: Set<ReferenceKey> = []
    private var actorFeet: [ReferenceKey: SIMD3<Float>] = [:]
    /// How each actor moved over the last step, units per second.
    private var actorVelocities: [ReferenceKey: SIMD3<Float>] = [:]

    public init(
        settings: ImpulseSettings = .vanilla,
        water: WaterImpactSettings = .vanilla,
        world: (any ImpulseWorld)? = nil
    ) {
        self.settings = settings
        self.water = water
        self.world = world
    }

    public func advance(deltaTime: Float = 0) {
        guard let world else { return }
        let actors = world.impulseActors()
        let bodies = world.impulseBodies()
        splash(actors: actors, bodies: bodies, deltaTime: deltaTime, world: world)
        noteMovement(of: actors, deltaTime: deltaTime)
        strike(actors: actors, bodies: bodies, world: world)
        for collision in collisions.update(bodies) {
            thrownByPlayer.remove(collision.body)
            world.playCollision(collision)
            record(.collision(collision))
        }
        knockInFastWater(actors, world: world)
    }

    private func noteMovement(of actors: [MeleeTarget], deltaTime: Float) {
        let before = actorFeet
        actorFeet = Dictionary(actors.map { ($0.key, $0.feet) }) { first, _ in first }
        actorVelocities = deltaTime > 0
            ? actorFeet.reduce(into: [:]) { velocities, actor in
                velocities[actor.key] = before[actor.key].map { (actor.value - $0) / deltaTime }
            } : [:]
    }

    /// Marks a body so it cannot hurt the player until its first hit.
    public func markThrownByPlayer(_ body: ReferenceKey) {
        thrownByPlayer.insert(body)
    }

    /// Notes a push another runtime made, for the readout.
    public func record(_ event: ImpulseEvent) {
        events.append(event)
        if events.count > Self.eventLimit {
            events.removeFirst(events.count - Self.eventLimit)
        }
    }

    /// Shows and logs a splash.
    func play(_ splash: SplashEvent) {
        splashCount += 1
        world?.showSplash(splash)
        record(.splash(splash))
    }

    private func splash(
        actors: [MeleeTarget], bodies: [ImpulseBody], deltaTime: Float, world: any ImpulseWorld
    ) {
        let wading = actors.map { actor in
            WaterSample(
                key: actor.key, position: actor.feet, mass: nil,
                waterHeight: world.waterHeight(at: SIMD2(actor.feet.x, actor.feet.y))
            )
        }
        let falling = zip(actors, wading).compactMap { actor, sample in
            world.actorSplashBody(of: actor.key).map {
                ActorWaterSample(
                    key: actor.key, feet: actor.feet, waterHeight: sample.waterHeight, body: $0
                )
            }
        }
        for splash in actorSplashes.update(falling, deltaTime: deltaTime, settings: water) {
            splashCount += 1
            world.showActorSplash(splash)
            record(.actorSplash(splash))
        }
        let loose = bodies.map { body in
            WaterSample(
                key: body.key, position: body.position, mass: body.mass,
                waterHeight: world.waterHeight(at: SIMD2(body.position.x, body.position.y)),
                verticalSpeed: body.velocity.z
            )
        }
        for event in splashes.update(loose, deltaTime: deltaTime, settings: water)
            where !world.isDangerousWater(at: event.position)
        {
            play(event)
        }
        world.waterContacts((wading + loose).filter(\.isWading))
    }

    /// Damage runs on contacts only, so a body that touches nothing costs nothing. An actor's
    /// capsule is not in the body solver, so its contact is the capsule overlap. A body of
    /// an actor (the biped layers) hurts no actor: that contact is the actors' push.
    private func strike(actors: [MeleeTarget], bodies: [ImpulseBody], world: any ImpulseWorld) {
        var nowTouching: Set<[ReferenceKey]> = []
        thrownByPlayer.formIntersection(bodies.map(\.key))
        for body in bodies {
            strikeActors(actors, with: body, touching: &nowTouching, world: world)
            for touch in body.touches {
                let pair = [body.key, touch.struck]
                nowTouching.insert(pair)
                guard !touching.contains(pair) else { continue }
                thrownByPlayer.remove(body.key)
                let struck = PhysicsDamage.objectDamage(
                    otherMass: touch.otherMass, speed: touch.speed, settings: settings
                )
                if struck > 0, world.applyPhysicsDestruction(struck, to: touch.struck) {
                    record(.physicsDamage(body: body.key, struck: touch.struck, damage: struck))
                }
            }
        }
        touching = nowTouching
    }

    private func strikeActors(
        _ actors: [MeleeTarget], with body: ImpulseBody,
        touching nowTouching: inout Set<[ReferenceKey]>,
        world: any ImpulseWorld
    ) {
        guard body.kind != .biped else { return }
        // An actor can only make the hit softer, so a body too slow at rest hurts no one.
        guard simd_length(body.velocity) > settings.physicsDamageSpeedMin else { return }
        let sparesPlayer = thrownByPlayer.contains(body.key)
        for actor in actors where actor.key != body.key && Self.touches(body, actor) {
            if sparesPlayer, actor.key == .player { continue }
            let speed = PhysicsDamage.strikeSpeed(
                body: body.velocity, actor: actorVelocities[actor.key] ?? SIMD3()
            )
            let damage = PhysicsDamage.damage(mass: body.mass, speed: speed, settings: settings)
            guard damage > 0 else { continue }
            let pair = [body.key, actor.key]
            nowTouching.insert(pair)
            guard !touching.contains(pair), world.applyPhysicsDamage(damage, to: actor.key)
            else { continue }
            thrownByPlayer.remove(body.key)
            record(.physicsDamage(body: body.key, struck: actor.key, damage: damage))
        }
    }

    private func knockInFastWater(_ actors: [MeleeTarget], world: any ImpulseWorld) {
        var stillIn: Set<ReferenceKey> = []
        for actor in actors {
            guard
                let current = world.waterCurrent(at: actor.feet),
                WaterImpacts.knocksDown(
                    flowSpeed: simd_length(SIMD2(current.x, current.y)) / WaterImpacts.havokScale,
                    raceSize: world.raceSize(of: actor.key), settings: water
                )
            else { continue }
            let flow = SIMD2(current.x, current.y)
            stillIn.insert(actor.key)
            guard !inFastWater.contains(actor.key) else { continue }
            let velocity = SIMD3(flow.x, flow.y, 0)
            if world.knockActor(actor.key, velocity: velocity, knockdown: true) {
                record(.knock(
                    actor.key, speed: simd_length(flow), knockdown: true, cause: .water
                ))
            }
        }
        inFastWater = stillIn
    }

    static func touches(_ body: ImpulseBody, _ actor: MeleeTarget) -> Bool {
        let (first, second) = actor.segment
        let near = DynamicCollisionMath.closestPoint(
            onSegment: (first, second), to: body.position
        )
        let reach = actor.capsule.radius + body.boundingRadius
        return simd_distance_squared(near, body.position) <= reach * reach
    }
}
