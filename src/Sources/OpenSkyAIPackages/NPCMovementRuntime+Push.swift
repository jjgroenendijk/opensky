// Each walker pushes the characters it touches, by the character controller's push rule
// (docs/engine/character-contacts.md).

public import OpenSkyFormatsESM
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd

/// A push the movement runtime gave a character it does not move itself.
nonisolated public struct NPCCharacterPush: Equatable, Sendable {
    public let actor: ReferenceKey
    /// Units per second on the ground plane.
    public let velocity: SIMD2<Float>

    public init(actor: ReferenceKey, velocity: SIMD2<Float>) {
        self.actor = actor
        self.velocity = velocity
    }
}

extension NPCMovementRuntime {
    /// Every walker and standing actor but `excluded`, as walls round `feetHeight`.
    public func characterBodies(
        standing: [NPCNeighbour], feetHeight: Float, excluding excluded: Set<ReferenceKey>
    ) -> [StaticCollisionShape] {
        NPCAvoidance.bodyShapes(
            crowd(standing: standing).filter { !excluded.contains($0.key) },
            feetHeight: feetHeight
        )
    }

    /// The pushes for the player and the standing actors since the last call.
    public mutating func takeCharacterPushes() -> [NPCCharacterPush] {
        defer { pendingCharacterPushes = [] }
        return pendingCharacterPushes
    }

    /// Every walker pushes each character it touches, where it stands after this step. A
    /// walker or a slide takes the push at once; the rest wait in `pendingCharacterPushes`.
    mutating func pushTouchedCharacters(world: NPCMovementWorld) {
        let crowd = neighbourSnapshot(world: world)
        for pusher in crowd {
            guard let mover = movers[pusher.key] else { continue }
            let airborne = CharacterPush.isAirborne(
                isGrounded: mover.controller.isGrounded,
                verticalVelocity: mover.controller.verticalVelocity
            )
            // The walk speed it asked for: a walker held against a body still pushes it.
            let wanted = mover.lastStep.map { simd_length($0.wanted) > 0 ? $0.speed : 0 } ?? 0
            guard wanted > 0 || airborne else { continue }
            let touchable = world.towsCart(pusher.key)
                ? world.bodiesBlockingCart(of: pusher.key, among: crowd) : crowd
            for other in touchable where other.key != pusher.key {
                let allowed = CharacterPush.pushes(
                    pusher: CharacterPush.priority(isPlayer: false),
                    pushed: CharacterPush.priority(isPlayer: other.key == .player),
                    resists: !world.isPushable(other.key)
                )
                guard
                    allowed,
                    let away = CharacterPush.contact(
                        pusher: pusher.pushBody,
                        touched: other.pushBody
                    )
                else { continue }
                let velocity = CharacterPush.velocity(
                    pusherSpeed: wanted, pusherAirborne: airborne, away: away
                )
                give(velocity, to: other.key)
            }
        }
    }

    private mutating func give(_ velocity: SIMD2<Float>, to actor: ReferenceKey) {
        if movers[actor] != nil {
            movers[actor]?.controller.takeCharacterPush(velocity)
        } else if slides[actor] != nil {
            slides[actor]?.takeCharacterPush(velocity)
        } else {
            pendingCharacterPushes.append(NPCCharacterPush(actor: actor, velocity: velocity))
        }
    }
}

nonisolated extension NPCNeighbour {
    /// The circles the body covers on the ground plane, as tall as its span.
    var pushBody: CharacterPushBody {
        CharacterPushBody(
            parts: longBody?.footprint ?? [(centre: position, radius: radius)], span: span
        )
    }
}
