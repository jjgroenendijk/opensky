// What melee magnetism turns with: the object under the crosshair
// (docs/skyrim/combat/assist.md#melee-magnetism).

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkySessionInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What the crosshair pick of melee magnetism reads.
public struct MagnetismSightingInput {
    public var actors: [CombatActorObservation] = []
    public var ownMount: ReferenceKey?
    /// The rule runs only while a gamepad is on.
    public var usesGamepad = false
    /// How far away an actor counts: the use key's reach, or that of a Telekinesis effect.
    public var actorReach = InteractionReach.normal.cast
    /// The crosshair's activation target, and its key when it is an actor.
    public var crosshair: InteractionTarget?
    public var crosshairActor: ReferenceKey?
    /// How far along the ray the first solid object is, or nil with none.
    public var wallDistance: (InteractionRay) -> Float? = { _ in nil }

    public init() {}
}

extension ActorWorldAdapter {
    /// The crosshair's activation target when it is an actor, else the last actor on the view
    /// ray before a wall, else the object the crosshair can activate. Nil for a dead actor and
    /// for the player's own mount.
    public static func magnetismSighting(
        along ray: InteractionRay, _ input: MagnetismSightingInput
    ) -> MeleeMagnetism.Sighting? {
        MagnetismReads.magnetismSighting(along: ray, input)
    }

    public func magnetismSighting(along ray: InteractionRay) -> MeleeMagnetism.Sighting? {
        SightingReads(owner: self).magnetismSighting(along: ray)
    }
}

extension ActorWorldAdapter {
    /// Picks the object the rule works on.
    enum MagnetismReads {
        static func magnetismSighting(
            along ray: InteractionRay, _ input: MagnetismSightingInput
        ) -> MeleeMagnetism.Sighting? {
            guard
                input.usesGamepad,
                let ray = InteractionRay(
                    origin: ray.origin, direction: ray.direction,
                    maximumDistance: input.actorReach
                )
            else { return nil }
            let actors = input.actors.filter { $0.key != .player }
            let bodies = actors.map { MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule) }
            let picked = input.crosshairActor ?? MeleeMagnetismPick.lastActor(
                along: ray, actors: bodies, wallDistance: input.wallDistance(ray)
            )
            if let actor = actors.first(where: { $0.key == picked }) {
                guard !actor.isDead, actor.key != input.ownMount else { return nil }
                return MeleeMagnetism.Sighting(actor: actor.key, position: actor.feet)
            }
            guard let target = input.crosshair, counts(target.interaction) else { return nil }
            return MeleeMagnetism.Sighting(actor: nil, position: target.hitPosition)
        }

        /// Containers, doors, trees, plants, and furniture do not count as an object.
        private static func counts(_ interaction: PlacedInteraction) -> Bool {
            switch interaction.action {
            case .activate, .take: true
            case .talk, .open, .search, .harvest, .use: false
            }
        }
    }
}

extension ActorWorldAdapter {
    /// Reads what the pick needs from the running game.
    struct SightingReads {
        let owner: ActorWorldAdapter

        func magnetismSighting(along ray: InteractionRay) -> MeleeMagnetism.Sighting? {
            let game = owner.game
            var input = MagnetismSightingInput()
            input.actors = owner.combatActors()
            input.usesGamepad = owner.gamepads.menuRouter.gamepads.count >= 1
            if holdsTelekinesis {
                input.actorReach = max(
                    input.actorReach, game.magic.holdSettings.telekinesisReach
                )
            }
            input.ownMount = game.mounts.lastMount
            input.crosshair = game.streamer.interactionTarget
            input.crosshairActor = input.crosshair.flatMap {
                game.streamer.referenceEntry(formID: $0.interaction.reference)?.key
            }
            input.wallDistance = { [streamer = game.streamer] in
                streamer.nearestCollisionHit(ray: $0)?.distance
            }
            return ActorWorldAdapter.magnetismSighting(along: ray, input)
        }

        private var holdsTelekinesis: Bool {
            guard
                let index = ActorValueIdentity.index(named: "Telekinesis"),
                let holder = owner.actorValueHolder(for: .player)
            else { return false }
            return owner.game.actorValues.runtime?.value(at: index, on: holder) ?? 0 > 0
        }
    }
}
