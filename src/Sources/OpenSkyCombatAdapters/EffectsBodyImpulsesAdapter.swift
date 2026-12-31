import Foundation
import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `EffectsBodyImpulsesAdapter` reads from the session.
@MainActor
public protocol EffectsBodyImpulsesHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hazardWorld: any HazardWorldPort { get }
    var magicWorld: any MagicWorldPort { get }
    var mapWorld: any MapWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var renderer: (any RendererPort)? { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
public struct EffectsBodyImpulsesAdapter {
    public let game: any EffectsBodyImpulsesHost
    public let effects: any EffectsPort
    public let locator: EffectsLocatorAdapter
    let worldState: any WorldStateStorePort
    let state: EffectsPartState
}

extension EffectsBodyImpulsesAdapter {
    /// Closer than this, in units, the push from the source has no direction.
    private static let sameSpot: Float = 0.001

    // The splash sound. No setting names it, so this is the one `SNDR` whose editor
    // ID says so. [WARNING] Not confirmed against the game.

    public func makeImpulses(world: any ImpulseWorld) -> ImpulseRuntime {
        guard let settings = game.combatRecords?.gameSettings
        else { return ImpulseRuntime(world: world) }
        let text: GameTextResolver = { [game] in game.mapWorld.text($0) }
        return ImpulseRuntime(
            settings: ImpulseSettings.resolve(store: settings),
            water: WaterImpactSettings.resolve(store: settings, text: text),
            world: world
        )
    }

    public func impulseBodies() -> [ImpulseBody] {
        contacts.impulseBodies()
    }

    public func playCollision(_ collision: BodyCollision) {
        contacts.playCollision(collision)
    }

    public func applyBodyImpulse(_ impulse: BodyImpulse) {
        game.streamer.dynamicBodies.applyImpulse(
            impulse.linear, at: impulse.point, to: impulse.key, angularScale: impulse.angularScale,
            angular: impulse.angular
        )
    }

    /// Knocked down and not getting up yet.
    func isOnGround(_ actor: ReferenceKey) -> Bool {
        if case .down = game.ragdoll.knockdowns.phases[actor] {
            return true
        }
        return false
    }

    /// The living: a corpse lies in its ragdoll.
    public func impulseActors() -> [MeleeTarget] {
        splashesAndActors.impulseActors()
    }

    public func waterContacts(_ contacts: [WaterSample]) {
        game.renderer?.updateWaders(contacts.compactMap { contact in
            contact.waterHeight.map {
                (key: contact.key, position: SIMD3(contact.position.x, contact.position.y, $0))
            }
        })
    }

    public func waterHeight(at position: SIMD2<Float>) -> Float? {
        game.streamer.collision.sampleWaterHeight(at: position)
    }

    public func waterCurrent(at point: SIMD3<Float>) -> SIMD3<Float>? {
        game.streamer.collision.water(at: point)?.current
    }

    public func isDangerousWater(at point: SIMD3<Float>) -> Bool {
        game.streamer.collision.water(at: point)?.isDangerous ?? false
    }

    public func raceSize(of actor: ReferenceKey) -> Int {
        races.raceSize(of: actor)
    }

    public func waterPushRace(of actor: ReferenceKey) -> WaterPushRace {
        races.waterPushRace(of: actor)
    }

    public func isPushable(_ actor: ReferenceKey) -> Bool {
        races.isPushable(actor)
    }

    public func actorHealth(of actor: ReferenceKey) -> (current: Float, maximum: Float)? {
        game.combatWorld.health(of: actor)
    }

    public func knockDown(
        _ actor: ReferenceKey,
        from source: SIMD3<Float>,
        magnitude: Float
    ) -> Bool {
        knockDown(actor, from: source, magnitude: magnitude, staggerMult: 1)
    }

    /// Every knockdown lands here. A "No Knockdowns" race staggers instead, at the force
    /// after the incoming stagger perk entries, at most 1. An actor with no ragdoll, and
    /// the player, slides on its capsule at the knock's speed.
    public func knockDown(
        _ actor: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult: Float
    ) -> Bool {
        guard magnitude.isFinite, magnitude != 0, !races.isImmobile(actor) else { return false }
        if races.hasNoKnockdowns(actor) {
            return game.magicWorld.staggerActor(
                actor, magnitude: Self.noKnockdownStagger(
                    force: magnitude,
                    staggerMult: staggerMult
                )
            )
        }
        let downTime = game.combat.impulses?.settings.knockdownTime
            ?? ImpulseSettings.vanilla.knockdownTime
        if game.ragdoll.knockDown(actor, from: source, magnitude: magnitude, downTime: downTime) {
            return true
        }
        guard let feet = locator.trapPosition(of: actor) else { return false }
        let away = SIMD3(feet.x - source.x, feet.y - source.y, 0)
        guard simd_length(away) > Self.sameSpot else { return false }
        let speed = magnitude * GameplayImpulse.havokScale
        return knockActor(actor, velocity: simd_normalize(away) * speed, knockdown: true)
    }

    /// The stagger a "No Knockdowns" race takes instead of a knockdown.
    public static func noKnockdownStagger(force: Float, staggerMult: Float) -> Float {
        let stagger = max(0, force) * (staggerMult.isFinite ? max(0, staggerMult) : 1)
        return min(stagger, 1)
    }

    /// A push along the ground on the actor's capsule.
    public func knockActor(
        _ actor: ReferenceKey,
        velocity: SIMD3<Float>,
        knockdown _: Bool
    ) -> Bool {
        guard simd_length(velocity) > 0, velocity.x.isFinite, velocity.y.isFinite else {
            return false
        }
        guard actor == .player else {
            return game.streamer.actors.knockActor(actor, velocity: velocity)
        }
        game.gameSession?.knockPlayer(velocity)
        return true
    }

    public func applyPhysicsDamage(_ amount: Float, to actor: ReferenceKey) -> Bool {
        game.combat.applyHealthDamage(amount, to: actor, attacker: nil)
    }

    public func showSplash(_ splash: SplashEvent) {
        splashesAndActors.showSplash(splash)
    }

    public func actorSplashBody(of actor: ReferenceKey) -> ActorSplashBody? {
        splashesAndActors.actorSplashBody(of: actor)
    }

    public func showActorSplash(_ splash: ActorSplash) {
        splashesAndActors.showActorSplash(splash)
    }
}

extension EffectsBodyImpulsesAdapter {
    var contacts: EffectsBodyContacts {
        EffectsBodyContacts(game: game)
    }

    var races: EffectsRaceReads {
        EffectsRaceReads(game: game, worldState: worldState, state: state)
    }

    var splashesAndActors: EffectsSplashesAndActors {
        EffectsSplashesAndActors(game: game, effects: effects, turns: state.splashTurns)
    }
}

struct EffectsSplashesAndActors {
    let game: any EffectsBodyImpulsesHost
    let effects: any EffectsPort
    let turns: RandomStream

    /// The damaging water the player stands near shows no particle of any splash but an
    /// explosion's.
    func showSplash(_ splash: SplashEvent) {
        if splash.kind == .explosion {
            effects.showModel(
                splash.model, at: .point(splash.position), cause: .impact,
                look: (EffectArtTiming.instantSeconds, splash.scale)
            )
        } else if !isPlayerWaterDangerous {
            showParticle(splash.model, at: splash.position, scale: splash.scale)
        }
        for _ in 0 ..< splash.kind.ripples {
            addRipple(at: splash.position)
        }
        guard let sound = splash.weight.sound else { return }
        game.audio.soundDirector?.playAnimationSound(
            editorID: sound, source: splash.source ?? .player, node: nil, at: splash.position
        )
    }

    /// OpenSky takes the capsule's centre height as the bound radius, as the camera fade does.
    func actorSplashBody(of actor: ReferenceKey) -> ActorSplashBody? {
        if actor == .player {
            guard let session = game.gameSession else { return nil }
            let capsule = PlayerCapsule.standard
            return ActorSplashBody(
                height: capsule.height, boundRadius: capsule.centreHeight,
                isAirborne: !session.walkController.isGrounded,
                walksOnWater: session.locomotion.walksOnWater
            )
        }
        guard let observed = game.actorWorld.combatActor(key: actor) else { return nil }
        let isAirborne = game.streamer.actors.npcMovement.airborneActors().contains(actor)
        return ActorSplashBody(
            height: observed.capsule.height * observed.scale,
            boundRadius: observed.capsule.centreHeight * observed.scale,
            isAirborne: isAirborne,
            // Only a body that falls can splash, and the speeds are costly to read.
            walksOnWater: isAirborne
                && game.streamer.actors.npcMovementSpeeds?(actor).walksOnWater == true
        )
    }

    /// The humanoid sound and a particle at the surface, unless the water there is damaging,
    /// then the size sound, a ripple, and a particle at the feet, unless the player's water is.
    func showActorSplash(_ splash: ActorSplash) {
        let director = game.audio.soundDirector
        director?.playSplashSound(
            editorID: ActorSplash.humanoidSound, at: splash.feet, volume: splash.humanoidVolume
        )
        if !isDangerousWater(at: splash.surface) {
            showParticle(splash.model, at: splash.surface, scale: 1)
        }
        if let sound = splash.weight.sound {
            director?.playAnimationSound(
                editorID: sound, source: splash.source, node: nil, at: splash.feet
            )
        }
        if !isPlayerWaterDangerous {
            showParticle(splash.model, at: splash.feet, scale: splash.scale)
        }
        addRipple(at: splash.feet)
    }

    /// A splash's particle lasts 1 s.
    static let splashSeconds: Float = 1
    /// The ripple map reaches this far from the player along x and y.
    static let rippleReach: Float = 512

    /// The particle, turned to a random side.
    private func showParticle(_ model: String, at position: SIMD3<Float>, scale: Float) {
        let turn = turns.float(in: -.pi ..< .pi)
        effects.showModel(
            model, at: .facing(position, forward: SIMD3(sin(turn), cos(turn), 0)),
            cause: .impact, look: (Self.splashSeconds, scale)
        )
    }

    private func addRipple(at position: SIMD3<Float>) {
        if let player = game.gameSession?.walkController.feetPosition {
            let away = simd_abs(position - player)
            guard max(away.x, away.y) <= Self.rippleReach else { return }
        }
        game.renderer?.addWaterRipple(at: position)
    }

    private var isPlayerWaterDangerous: Bool {
        (game.gameSession?.walkController.feetPosition).map(isDangerousWater(at:)) ?? false
    }

    private func isDangerousWater(at point: SIMD3<Float>) -> Bool {
        game.streamer.collision.water(at: point)?.isDangerous ?? false
    }

    /// The living: a corpse lies in its ragdoll.
    func impulseActors() -> [MeleeTarget] {
        game.hazardWorld.hazardCandidates().filter { target in
            target.key == .player || game.actorWorld.combatActor(key: target.key)?.isDead == false
        }
    }
}

/// The dynamic bodies the impulses push and the sounds their hits make, for
/// `EffectsBodyImpulsesAdapter`.
struct EffectsBodyContacts {
    let game: any EffectsBodyImpulsesHost

    func impulseBodies() -> [ImpulseBody] {
        game.streamer.dynamicBodies.referenceBodies.map { body in
            var impulseBody = ImpulseBody(
                key: body.key, reference: body.reference, position: body.position,
                velocity: body.linearVelocity, mass: body.definition.mass,
                boundingRadius: body.definition.boundingRadius,
                kind: ImpulseBodyKind(collisionLayer: body.definition.collisionLayer),
                material: body.definition.material
            )
            impulseBody.surfaceMaterial = surfaceMaterial(of: body.lastSurface)
            impulseBody.touches = body.isSleeping ? [] : touches(of: body)
            return impulseBody
        }
    }

    /// Each side of a contact takes the other side's mass: the struck reference this body's,
    /// and this body, from a static shape, none.
    private func touches(of body: DynamicBody) -> [ImpulseTouch] {
        body.touches.flatMap { touch -> [ImpulseTouch] in
            switch touch.struck {
            case let .body(key):
                return [ImpulseTouch(
                    struck: key,
                    otherMass: body.definition.mass,
                    speed: touch.speed
                )]
            case let .shape(reference):
                let struck = game.streamer.referenceEntry(formID: reference).map {
                    ImpulseTouch(
                        struck: $0.key,
                        otherMass: body.definition.mass,
                        speed: touch.speed
                    )
                }
                let itself = ImpulseTouch(struck: body.key, otherMass: 0, speed: touch.speed)
                return (struck.map { [$0] } ?? []) + [itself]
            }
        }
    }

    /// A shape without a `MATT`, such as the land, takes the land texture's under the point.
    private func surfaceMaterial(of touch: DynamicSurfaceTouch?) -> FormID? {
        guard let touch else { return nil }
        if let material = touch.material {
            return material
        }
        return game.streamer.collision.sampleTerrain(at: SIMD2(touch.point.x, touch.point.y))?
            .material
    }

    /// The body's material names the impact data set; the surface it hit picks the entry,
    /// as a weapon's impact does.
    func playCollision(_ collision: BodyCollision) {
        guard
            let store = game.combatRecords?.footstepStore,
            let dataSet = store.materialParents.impactDataSet(of: collision.material),
            let impact = MeleeImpactResolver(footsteps: store).resolve(
                dataSet: dataSet,
                material: collision.surface
            )
        else { return }
        game.combatWorld.playImpact(impact, at: collision.position, gain: collision.gain)
    }
}

/// What an actor's race says about water, pushes, and knockdowns, for
/// `EffectsBodyImpulsesAdapter`.
struct EffectsRaceReads {
    /// The states a race is read from.
    private static let sources: [WorldStateComponentKind] = [
        .playerIdentity, .leveledRoll, .actorRace
    ]

    let game: any EffectsBodyImpulsesHost
    let worldState: any WorldStateStorePort
    let state: EffectsPartState

    func raceSize(of actor: ReferenceKey) -> Int {
        race(of: actor)?.details.properties.map { Int($0.size) } ?? 1
    }

    /// How a current pushes `actor`: its race size and whether it only swims.
    func waterPushRace(of actor: ReferenceKey) -> WaterPushRace {
        let water = game.combat.impulses?.water ?? .vanilla
        let race = race(of: actor)
        guard
            let strong = WaterImpacts.strongCurrent(
                raceSize: race?.details.properties.map { Int($0.size) } ?? 1, settings: water
            )
        else { return .normal }
        let flags = race?.flags ?? []
        return WaterPushRace(
            strongCurrent: strong,
            isSwimOnly: flags.contains(.swims) && flags.isDisjoint(with: [.walks, .flies])
        )
    }

    func isPushable(_ actor: ReferenceKey) -> Bool {
        !(race(of: actor)?.flags.contains(.notPushable) ?? false)
    }

    func race(of actor: ReferenceKey) -> Race? {
        let revision = worldState.revision(of: Self.sources)
        if state.raceRevision != revision {
            state.races = [:]
            state.raceRevision = revision
        }
        if let known = state.races[actor] { return known }
        guard let resolver = game.combatRecords?.actorValueBaselines?.resolver else { return nil }
        let identity = ActorIdentityRecords(resolver: resolver)
        let form: FormID?
        if actor == .player {
            form = worldState.component(PlayerIdentityState.self, for: .player)?.race
        } else {
            guard let base = base(of: actor) else { return nil }
            form = identity.race(ofBase: base, roll: worldState.leveledRoll(
                of: actor, base: base, with: resolver.templates.leveling
            ))
        }
        let race = form.flatMap { identity.races[$0.rawValue] }
        state.races[actor] = .some(race)
        return race
    }

    func base(of actor: ReferenceKey) -> FormID? {
        game.streamer.residents.residentActorEntry(key: actor)?.placedActor?.base
    }

    func isImmobile(_ actor: ReferenceKey) -> Bool {
        race(of: actor)?.flags.contains(.immobile) == true
    }

    func hasNoKnockdowns(_ actor: ReferenceKey) -> Bool {
        race(of: actor)?.flags.contains(.noKnockdowns) == true
    }
}
