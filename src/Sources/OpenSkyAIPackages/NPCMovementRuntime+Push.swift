// Each walker pushes the characters it touches, by the character controller's push rule
// (docs/skyrim/physics/character-contacts.md).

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

    /// The velocity `actor` planned in its last step; zero for one that does not move here.
    public func plannedVelocity(of actor: ReferenceKey) -> SIMD3<Float> {
        (movers[actor]?.controller ?? slides[actor]?.controller)?.plannedVelocity ?? .zero
    }

    /// Every walker pushes each character it touches, where it stands after this step. A
    /// walker or a slide takes the push at once; the rest wait in `pendingCharacterPushes`.
    mutating func pushTouchedCharacters(world: NPCMovementWorld) {
        let contacts = TouchPushes(owner: self).contacts(world: world)
        for push in contacts.pushes {
            give(push.velocity, to: push.actor)
        }
        for (actor, turn) in contacts.turns {
            movers[actor]?.takeTurnAway(turn)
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
                neighbour.halfSize = mover.halfSize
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

        func contacts(
            world: NPCMovementWorld
        ) -> (pushes: [NPCCharacterPush], turns: [(ReferenceKey, NPCTurnAway)]) {
            var pushes: [NPCCharacterPush] = []
            var turns: [(ReferenceKey, NPCTurnAway)] = []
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
                    if let turn = turnAway(of: other, by: pusher, mover: mover, away: away) {
                        turns.append((other.key, turn))
                    }
                }
            }
            return (pushes, turns)
        }

        /// The turn a walking long body gives a walking long body it pushes at the rear.
        private func turnAway(
            of other: NPCNeighbour, by pusher: NPCNeighbour, mover: NPCMover, away: SIMD2<Float>
        ) -> NPCTurnAway? {
            guard
                pusher.longBody != nil, let touched = owner.movers[other.key],
                let shape = touched.longBody, let wanted = mover.lastStep?.wanted,
                simd_length(wanted) > 0,
                let contact = Self.contactPoint(pusher: pusher.pushBody, touched: other.pushBody)
            else { return nil }
            return NPCTurnAway.start(
                contact: contact, away: away, pusherHeading: simd_normalize(wanted),
                touched: NPCTurnAway.Touched(
                    centre: other.position,
                    facing: SIMD2(cosf(touched.yaw), sinf(touched.yaw)),
                    length: 2 * (shape.endOffset + shape.endRadius)
                )
            )
        }

        /// The point on the touched body nearest the pusher's closest part.
        static func contactPoint(
            pusher: CharacterPushBody, touched: CharacterPushBody
        ) -> SIMD2<Float>? {
            var best: (gap: Float, point: SIMD2<Float>)?
            for mine in pusher.parts {
                for part in touched.parts {
                    let towards = mine.centre - part.centre
                    let distance = simd_length(towards)
                    guard distance > 1e-4 else { continue }
                    let gap = distance - mine.radius - part.radius
                    if best.map({ gap < $0.gap }) ?? true {
                        best = (gap, part.centre + towards / distance * part.radius)
                    }
                }
            }
            return best?.point
        }
    }
}

extension NPCMovementRuntime {
    /// A walker's pitch becomes 0 at once; its roll stays.
    public mutating func clearPitch(of actor: ReferenceKey) {
        movers[actor]?.tilt.pitch = 0
    }
}
