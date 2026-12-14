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
        TouchPushes(owner: self)
            .characterBodies(standing: standing, feetHeight: feetHeight, excluding: excluded)
    }

    /// The pushes for the player and the standing actors since the last call.
    public mutating func takeCharacterPushes() -> [NPCCharacterPush] {
        defer { pendingCharacterPushes = [] }
        return pendingCharacterPushes
    }

    /// Every walker pushes each character it touches, where it stands after this step. A
    /// walker or a slide takes the push at once; the rest wait in `pendingCharacterPushes`.
    mutating func pushTouchedCharacters(world: NPCMovementWorld) {
        for push in TouchPushes(owner: self).pushes(world: world) {
            give(push.velocity, to: push.actor)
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

extension NPCMovementRuntime {
    /// Reads the crowd for the character bodies and for the pushes each walker gives.
    struct TouchPushes {
        let owner: NPCMovementRuntime

        func crowd(standing: [NPCNeighbour]) -> [NPCNeighbour] {
            let walking = owner.movers.keys.sorted().compactMap { key -> NPCNeighbour? in
                guard let mover = owner.movers[key] else { return nil }
                let feet = mover.controller.feetPosition
                let moved = mover.lastStep.map { simd_length(SIMD2($0.moved.x, $0.moved.y)) } ?? 0
                var neighbour = NPCNeighbour(
                    key: key, position: SIMD2(feet.x, feet.y), radius: mover.capsule.radius,
                    speed: moved > 0.01 ? mover.lastStep?.speed ?? 0 : 0
                )
                if moved > 0.01, let step = mover.lastStep {
                    neighbour.velocity = simd_normalize(SIMD2(step.moved.x, step.moved.y))
                        * step.speed
                }
                neighbour.isAIMoving = true
                neighbour.longBody = mover.longBody.map {
                    NPCNeighbourLongBody(shape: $0, feet: feet, yaw: mover.yaw)
                }
                neighbour.span = feet.z ... feet.z + mover.capsule.height
                return neighbour
            }
            let walkers = Set(owner.movers.keys)
            return walking + standing.filter { !walkers.contains($0.key) }
        }

        func characterBodies(
            standing: [NPCNeighbour], feetHeight: Float, excluding excluded: Set<ReferenceKey>
        ) -> [StaticCollisionShape] {
            NPCAvoidance.bodyShapes(
                crowd(standing: standing).filter { !excluded.contains($0.key) },
                feetHeight: feetHeight
            )
        }

        func pushes(world: NPCMovementWorld) -> [NPCCharacterPush] {
            var pushes: [NPCCharacterPush] = []
            let crowd = owner.neighbourSnapshot(world: world)
            for pusher in crowd {
                guard let mover = owner.movers[pusher.key] else { continue }
                let airborne = CharacterPush.isAirborne(
                    isGrounded: mover.controller.isGrounded,
                    verticalVelocity: mover.controller.verticalVelocity
                )
                // The walk speed it asked for: a walker held against a body still pushes it.
                let wanted = mover.lastStep.map { simd_length($0.wanted) > 0 ? $0.speed : 0 } ?? 0
                guard wanted > 0 || airborne else { continue }
                let touchable = world.towsCart(pusher.key)
                    ? world.bodiesBlockingCart(of: pusher.key, among: crowd) : crowd
                let slack = world.usesProxyController(pusher.key)
                    ? CharacterPush.proxyContactSlack : CharacterPush.contactSlack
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
                            touched: other.pushBody,
                            slack: slack
                        )
                    else { continue }
                    let velocity = CharacterPush.velocity(
                        pusherSpeed: wanted, pusherAirborne: airborne, away: away
                    )
                    pushes.append(NPCCharacterPush(actor: other.key, velocity: velocity))
                }
            }
            return pushes
        }
    }
}
